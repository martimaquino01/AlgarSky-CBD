-- 09 - Camada 2: auxiliares, utilizadores e passageiros
-- Formato simples de email: texto@texto.texto, sem espaços e com um só '@'.
CREATE OR REPLACE FUNCTION FN_EMAIL_VALIDO (p_email IN VARCHAR2) RETURN BOOLEAN IS
BEGIN
    IF p_email IS NULL THEN
        RETURN FALSE;
    END IF;
    RETURN p_email LIKE '_%@_%._%'
       AND INSTR(p_email, ' ') = 0
       AND INSTR(p_email, '@', 1, 2) = 0;
END;
/

-- Hash da palavra-passe (a palavra-passe nunca é guardada).
CREATE OR REPLACE FUNCTION FN_HASH_PASSWORD (p_password IN VARCHAR2) RETURN VARCHAR2 IS
    v_hash VARCHAR2(64);
BEGIN
    SELECT LOWER(RAWTOHEX(STANDARD_HASH(p_password, 'SHA256'))) INTO v_hash FROM DUAL;
    RETURN v_hash;
END;
/

-- O utilizador tem a permissão pedida (através dos seus perfis)?
CREATE OR REPLACE FUNCTION FN_TEM_PERMISSAO (
    p_id_utilizador IN NUMBER,
    p_permissao     IN VARCHAR2
) RETURN BOOLEAN IS
    v_total NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM UTILIZADOR_PERFIL up
    JOIN PERFIL_PERMISSAO pp ON pp.id_perfil = up.id_perfil
    JOIN PERMISSAO p         ON p.id_permissao = pp.id_permissao
    WHERE up.id_utilizador = p_id_utilizador
      AND p.codigo = p_permissao;
    RETURN v_total > 0;
END;
/

-- O utilizador existe, está ativo e tem a permissão pedida (através dos perfis).
CREATE OR REPLACE PROCEDURE SP_VALIDAR_PERMISSAO (
    p_origem        IN VARCHAR2,
    p_id_utilizador IN NUMBER,
    p_permissao     IN VARCHAR2
) IS
    v_ativo CHAR(1);
BEGIN
    SELECT MAX(ativo) INTO v_ativo FROM UTILIZADOR WHERE id_utilizador = p_id_utilizador;

    IF v_ativo IS NULL THEN
        SP_ERRO(p_origem, -20011, 'O utilizador ' || p_id_utilizador || ' nao existe.');
    END IF;
    IF v_ativo <> 'S' THEN
        SP_ERRO(p_origem, -20011, 'O utilizador ' || p_id_utilizador || ' esta inativo.');
    END IF;

    IF NOT FN_TEM_PERMISSAO(p_id_utilizador, p_permissao) THEN
        SP_ERRO(p_origem, -20011, 'O utilizador ' || p_id_utilizador || ' nao tem a permissao ' || p_permissao || '.');
    END IF;

    -- Fase 3: guarda na sessao quem esta a usar a aplicacao. Os triggers de
    -- auditoria leem-no com SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER').
    DBMS_SESSION.SET_IDENTIFIER(TO_CHAR(p_id_utilizador));
END;
/

-- Um cliente só pode atuar sobre o seu próprio passageiro: o passageiro com o
-- mesmo email da sua conta (os seus dados, as suas reservas, bilhetes e
-- pagamentos). Quem tem a permissão GERIR_OUTROS_PASSAGEIROS (ADMIN e
-- OPERADOR, ao balcão) pode atuar sobre qualquer passageiro.
-- Chamar depois de SP_VALIDAR_PERMISSAO (que já confirmou que o utilizador existe).
CREATE OR REPLACE PROCEDURE SP_VALIDAR_ACESSO_PASSAGEIRO (
    p_origem           IN VARCHAR2,
    p_id_utilizador    IN NUMBER,
    p_email_passageiro IN VARCHAR2
) IS
    v_email UTILIZADOR.email%TYPE;
BEGIN
    IF FN_TEM_PERMISSAO(p_id_utilizador, 'GERIR_OUTROS_PASSAGEIROS') THEN
        RETURN;
    END IF;

    SELECT email INTO v_email FROM UTILIZADOR WHERE id_utilizador = p_id_utilizador;

    IF p_email_passageiro IS NULL OR LOWER(TRIM(p_email_passageiro)) <> v_email THEN
        SP_ERRO(p_origem, -20011, 'O utilizador ' || p_id_utilizador || ' so pode gerir os dados e as '
                || 'reservas do seu proprio passageiro (email ' || v_email || ').');
    END IF;
END;
/

-- Regista uma operação importante no histórico (EVENTO_SISTEMA) - RF12.
-- Como todas as escritas da camada 2, passa pela camada 1 (SP_TABELA_INSERIR).
CREATE OR REPLACE PROCEDURE SP_REGISTAR_EVENTO (
    p_id_utilizador IN NUMBER,
    p_tipo          IN VARCHAR2,
    p_descricao     IN VARCHAR2
) IS
    v_id_evento NUMBER;
BEGIN
    SP_TABELA_INSERIR('EVENTO_SISTEMA',
        T_LISTA('id_utilizador', 'tipo_evento', 'descricao'),
        T_LISTA(TO_CHAR(p_id_utilizador), p_tipo, SUBSTR(p_descricao, 1, 1000)),
        v_id_evento);
END;
/

-- Cria uma conta de utilizador e atribui-lhe um perfil.
-- Regras: formato do email; palavra-passe com 8+ caracteres; perfil existente;
-- email não repetido. O registo feito pelo próprio cliente (p_id_criador nulo)
-- só pode criar contas PASSAGEIRO; contas ADMIN/OPERADOR só podem ser criadas
-- por um utilizador com a permissão GERIR_UTILIZADORES (o administrador).
CREATE OR REPLACE PROCEDURE SP_REGISTAR_UTILIZADOR (
    p_email         IN  VARCHAR2,
    p_password      IN  VARCHAR2,
    p_perfil        IN  VARCHAR2,-- "ADMIN", "OPERADOR" ou "PASSAGEIRO"
    p_id_utilizador OUT NUMBER,
    p_id_criador    IN  NUMBER DEFAULT NULL  -- quem cria a conta (nulo = o próprio cliente)
) IS
    c_origem    CONSTANT VARCHAR2(30) := 'SP_REGISTAR_UTILIZADOR';
    v_email     VARCHAR2(4000) := LOWER(TRIM(p_email));
    v_perfil    VARCHAR2(4000) := UPPER(TRIM(p_perfil));
    v_id_perfil NUMBER;
    v_id_aux    NUMBER;
BEGIN
    SAVEPOINT inicio;

    IF v_perfil <> 'PASSAGEIRO' THEN
        IF p_id_criador IS NULL THEN
            SP_ERRO(c_origem, -20011, 'Uma conta com o perfil ' || v_perfil
                    || ' so pode ser criada por um administrador.');
        END IF;
        SP_VALIDAR_PERMISSAO(c_origem, p_id_criador, 'GERIR_UTILIZADORES');
    END IF;

    IF NOT FN_EMAIL_VALIDO(v_email) THEN
        SP_ERRO(c_origem, -20010, 'Formato de email invalido: ' || p_email);
    END IF;

    IF p_password IS NULL OR LENGTH(p_password) < 8 THEN
        SP_ERRO(c_origem, -20010, 'A palavra-passe tem de ter pelo menos 8 caracteres.');
    END IF;

    SELECT MAX(id_perfil) INTO v_id_perfil FROM PERFIL WHERE nome = v_perfil;
    IF v_id_perfil IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O perfil ' || p_perfil || ' nao existe.');
    END IF;

    SP_TABELA_INSERIR('UTILIZADOR',
        T_LISTA('email', 'password_hash', 'ativo'),
        T_LISTA(v_email, FN_HASH_PASSWORD(p_password), 'S'),
        p_id_utilizador);

    SP_TABELA_INSERIR('UTILIZADOR_PERFIL',
        T_LISTA('id_utilizador', 'id_perfil'),
        T_LISTA(TO_CHAR(p_id_utilizador), TO_CHAR(v_id_perfil)),
        v_id_aux);

    SP_REGISTAR_EVENTO(p_id_utilizador, 'REGISTAR_UTILIZADOR',
        'Utilizador ' || v_email || ' registado com o perfil ' || v_perfil);
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        IF SQLCODE = -20007 THEN
            -- tradução do erro de duplicado (UNIQUE do email) num erro de negócio
            SP_ERRO(c_origem, -20010, 'Email ja registado: ' || v_email);
        ELSE
            SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
        END IF;
END;
/

-- Verifica email e palavra-passe (login). Devolve o id do utilizador.
-- Regras: credenciais corretas; conta ativa. Tentativas falhadas ficam no log.
CREATE OR REPLACE PROCEDURE SP_AUTENTICAR_UTILIZADOR (
    p_email         IN  VARCHAR2,
    p_password      IN  VARCHAR2,
    p_id_utilizador OUT NUMBER
) IS
    c_origem CONSTANT VARCHAR2(30) := 'SP_AUTENTICAR_UTILIZADOR';
    v_email  VARCHAR2(4000) := LOWER(TRIM(p_email));
    v_hash   VARCHAR2(64);
    v_id     NUMBER;
    v_ativo  CHAR(1);
BEGIN
    SAVEPOINT inicio;

    v_hash := FN_HASH_PASSWORD(p_password);

    SELECT MAX(id_utilizador), MAX(ativo) INTO v_id, v_ativo
    FROM UTILIZADOR
    WHERE email = v_email AND password_hash = v_hash;

    IF v_id IS NULL THEN
        SP_ERRO(c_origem, -20011, 'Email ou palavra-passe incorretos (' || v_email || ').');
    END IF;
    IF v_ativo <> 'S' THEN
        SP_ERRO(c_origem, -20011, 'A conta ' || v_email || ' esta inativa.');
    END IF;

    SP_REGISTAR_EVENTO(v_id, 'LOGIN', 'Inicio de sessao de ' || v_email);
    p_id_utilizador := v_id;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/

-- Regista um passageiro. Permissão: GERIR_PASSAGEIROS.
-- Regras: nome obrigatório; formato do email; email e documento não repetidos;
-- um cliente só pode registar o seu próprio passageiro (mesmo email da conta)
CREATE OR REPLACE PROCEDURE SP_REGISTAR_PASSAGEIRO (
    p_id_utilizador   IN  NUMBER,
    p_nome            IN  VARCHAR2,
    p_email           IN  VARCHAR2,
    p_documento       IN  VARCHAR2,
    p_data_nascimento IN  DATE,
    p_id_passageiro   OUT NUMBER
) IS
    c_origem    CONSTANT VARCHAR2(30) := 'SP_REGISTAR_PASSAGEIRO';
    v_email     VARCHAR2(4000) := LOWER(TRIM(p_email));
    v_documento VARCHAR2(4000) := UPPER(TRIM(p_documento));
    v_total     NUMBER;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_PASSAGEIROS');

    IF TRIM(p_nome) IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O nome do passageiro e obrigatorio.');
    END IF;

    IF NOT FN_EMAIL_VALIDO(v_email) THEN
        SP_ERRO(c_origem, -20010, 'Formato de email invalido: ' || p_email);
    END IF;

    SP_VALIDAR_ACESSO_PASSAGEIRO(c_origem, p_id_utilizador, v_email);

    SELECT COUNT(*) INTO v_total FROM PASSAGEIRO WHERE LOWER(email) = v_email;
    IF v_total > 0 THEN
        SP_ERRO(c_origem, -20010, 'Email ja registado: ' || v_email);
    END IF;

    SELECT COUNT(*) INTO v_total FROM PASSAGEIRO WHERE UPPER(documento_identificacao) = v_documento;
    IF v_total > 0 THEN
        SP_ERRO(c_origem, -20010, 'Documento de identificacao ja registado: ' || v_documento);
    END IF;

    IF p_data_nascimento > SYSDATE OR p_data_nascimento < DATE '1900-01-01' THEN
        SP_ERRO(c_origem, -20010, 'Data de nascimento invalida: tem de estar entre 1900 e hoje.');
    END IF;

    SP_TABELA_INSERIR('PASSAGEIRO',
        T_LISTA('nome', 'email', 'documento_identificacao', 'data_nascimento'),
        T_LISTA(TRIM(p_nome), v_email, v_documento, TO_CHAR(p_data_nascimento, 'YYYY-MM-DD')),
        p_id_passageiro);

    SP_REGISTAR_EVENTO(p_id_utilizador, 'REGISTAR_PASSAGEIRO',
        'Passageiro ' || p_id_passageiro || ' (' || v_email || ') registado');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        IF SQLCODE = -20007 THEN
            SP_ERRO(c_origem, -20010, 'Email ou documento ja registado.');
        ELSE
            SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
        END IF;
END;
/
