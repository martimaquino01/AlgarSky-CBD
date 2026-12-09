-- 11 - Camada 2: reservas e bilhetes
-- Cria uma reserva PENDENTE para um passageiro. Permissão: GERIR_RESERVAS.
-- Regras: o passageiro existe; um cliente só cria reservas para o seu próprio passageiro
CREATE OR REPLACE PROCEDURE SP_CRIAR_RESERVA (
    p_id_utilizador IN  NUMBER,
    p_id_passageiro IN  NUMBER,
    p_id_reserva    OUT NUMBER
) IS
    c_origem CONSTANT VARCHAR2(30) := 'SP_CRIAR_RESERVA';
    v_email  PASSAGEIRO.email%TYPE;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_RESERVAS');

    SELECT MAX(email) INTO v_email FROM PASSAGEIRO WHERE id_passageiro = p_id_passageiro;
    IF v_email IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O passageiro ' || p_id_passageiro || ' nao existe.');
    END IF;
    SP_VALIDAR_ACESSO_PASSAGEIRO(c_origem, p_id_utilizador, v_email);

    SP_TABELA_INSERIR('RESERVA',
        T_LISTA('id_passageiro', 'estado'),
        T_LISTA(TO_CHAR(p_id_passageiro), 'PENDENTE'),
        p_id_reserva);

    SP_REGISTAR_EVENTO(p_id_utilizador, 'CRIAR_RESERVA',
        'Reserva ' || p_id_reserva || ' criada para o passageiro ' || p_id_passageiro);
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/

-- Emite um bilhete de um voo numa reserva. Permissão: GERIR_RESERVAS.
-- Regras: a reserva existe e está PENDENTE; o voo existe, está AGENDADO ou
-- ATRASADO e ainda não partiu; preço > 0; lugar no formato fila+letra; voo não
-- lotado; lugar livre (índice único); passageiro sem outro bilhete no voo;
-- um cliente só emite bilhetes nas reservas do seu próprio passageiro
CREATE OR REPLACE PROCEDURE SP_EMITIR_BILHETE (
    p_id_utilizador IN  NUMBER,
    p_id_reserva    IN  NUMBER,
    p_id_voo        IN  NUMBER,
    p_lugar         IN  VARCHAR2,
    p_preco         IN  NUMBER,
    p_id_bilhete    OUT NUMBER
) IS
    c_origem         CONSTANT VARCHAR2(30) := 'SP_EMITIR_BILHETE';
    v_lugar          VARCHAR2(4000) := UPPER(TRIM(p_lugar));
    v_estado_reserva VARCHAR2(20);
    v_id_passageiro  NUMBER;
    v_email          PASSAGEIRO.email%TYPE;
    v_estado_voo     VARCHAR2(20);
    v_partida        DATE;
    v_capacidade     NUMBER;
    v_filas          NUMBER;
    v_fila           NUMBER;
    v_letra          VARCHAR2(10);
    v_ocupados       NUMBER;
    v_total          NUMBER;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_RESERVAS');

    -- reserva (e email do passageiro, para saber de quem é)
    SELECT MAX(r.estado), MAX(r.id_passageiro), MAX(p.email)
    INTO v_estado_reserva, v_id_passageiro, v_email
    FROM RESERVA r
    JOIN PASSAGEIRO p ON p.id_passageiro = r.id_passageiro
    WHERE r.id_reserva = p_id_reserva;
    IF v_estado_reserva IS NULL THEN
        SP_ERRO(c_origem, -20010, 'A reserva ' || p_id_reserva || ' nao existe.');
    END IF;
    SP_VALIDAR_ACESSO_PASSAGEIRO(c_origem, p_id_utilizador, v_email);

    IF v_estado_reserva <> 'PENDENTE' THEN
        SP_ERRO(c_origem, -20010, 'So e possivel emitir bilhetes em reservas PENDENTES (a reserva '
                || p_id_reserva || ' esta ' || v_estado_reserva || ').');
    END IF;

    -- voo e capacidade do avião
    SELECT MAX(v.estado), MAX(v.data_partida_prevista), MAX(t.capacidade_maxima)
    INTO v_estado_voo, v_partida, v_capacidade
    FROM VOO v
    JOIN AVIAO a      ON a.id_aviao = v.id_aviao
    JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
    WHERE v.id_voo = p_id_voo;
    IF v_estado_voo IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O voo ' || p_id_voo || ' nao existe.');
    END IF;

    -- Bloqueia a linha do voo ate ao fim da transacao (row lock TX). Dois bilhetes
    -- emitidos ao mesmo tempo para este voo esperam um pelo outro, por isso a contagem
    -- da lotacao mais abaixo nunca deixa vender mais lugares do que a capacidade.
    SELECT estado INTO v_estado_voo FROM VOO WHERE id_voo = p_id_voo FOR UPDATE;

    IF v_estado_voo NOT IN ('AGENDADO', 'ATRASADO') OR v_partida <= SYSDATE THEN
        SP_ERRO(c_origem, -20010, 'O voo ' || p_id_voo || ' ja nao aceita bilhetes (estado: ' || v_estado_voo || ').');
    END IF;

    IF p_preco IS NULL OR p_preco <= 0 THEN
        SP_ERRO(c_origem, -20010, 'O preco do bilhete tem de ser maior que zero.');
    END IF;

    -- formato do lugar: fila (1 até capacidade) + letra de A a F
    v_filas := CEIL(v_capacidade / 6);
    v_fila  := FN_TEXTO_PARA_NUMERO(SUBSTR(v_lugar, 1, LENGTH(v_lugar) - 1));
    v_letra := SUBSTR(v_lugar, -1);
    IF v_fila IS NULL OR v_fila <> TRUNC(v_fila) OR v_fila < 1 OR v_fila > v_filas
       OR v_letra NOT IN ('A', 'B', 'C', 'D', 'E', 'F') THEN
        SP_ERRO(c_origem, -20010, 'Lugar invalido: ' || p_lugar || ' (use fila de 1 a ' || v_filas
                || ' e letra de A a F, ex.: 12A).');
    END IF;

    -- lotação: depende de outras tabelas, por isso não pode ser um CHECK
    SELECT COUNT(*) INTO v_ocupados FROM BILHETE WHERE id_voo = p_id_voo AND estado <> 'CANCELADO';
    IF v_ocupados >= v_capacidade THEN
        SP_ERRO(c_origem, -20010, 'O voo ' || p_id_voo || ' esta lotado (' || v_capacidade || ' lugares).');
    END IF;

    -- lugar ocupado: nao e preciso um SELECT, o indice unico idx_uk_bilhete_voo_lugar
    -- recusa o INSERT e o erro e traduzido no bloco EXCEPTION (ver no fim)

    -- duplicação: o mesmo passageiro não pode ter dois bilhetes no mesmo voo
    SELECT COUNT(*) INTO v_total
    FROM BILHETE b
    JOIN RESERVA r ON r.id_reserva = b.id_reserva
    WHERE b.id_voo = p_id_voo
      AND b.estado <> 'CANCELADO'
      AND r.id_passageiro = v_id_passageiro;
    IF v_total > 0 THEN
        SP_ERRO(c_origem, -20010, 'O passageiro ' || v_id_passageiro || ' ja tem um bilhete para o voo ' || p_id_voo || '.');
    END IF;

    SP_TABELA_INSERIR('BILHETE',
        T_LISTA('id_reserva', 'id_voo', 'lugar', 'preco', 'estado'),
        T_LISTA(TO_CHAR(p_id_reserva), TO_CHAR(p_id_voo), v_lugar, TO_CHAR(p_preco), 'VALIDO'),
        p_id_bilhete);

    SP_REGISTAR_EVENTO(p_id_utilizador, 'EMITIR_BILHETE',
        'Bilhete ' || p_id_bilhete || ' (voo ' || p_id_voo || ', lugar ' || v_lugar || ') na reserva ' || p_id_reserva);
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        IF SQLCODE = -20007 THEN
            -- índice único (voo, lugar): DUP_VAL_ON_INDEX traduzido para erro de negócio
            SP_ERRO(c_origem, -20010, 'O lugar ' || v_lugar || ' ja esta ocupado no voo ' || p_id_voo || '.');
        ELSE
            SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
        END IF;
END;
/
