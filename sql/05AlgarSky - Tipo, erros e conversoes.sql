-- 05 - Tipo T_LISTA, tratamento de erros e funcoes de conversao

-- Lista de textos. ex: T_LISTA("codigo", "nome")
CREATE OR REPLACE TYPE T_LISTA AS TABLE OF VARCHAR2(4000);
/

-- LOG E TRATAMENTO DE ERROS
-- Grava o erro em LOG_ERRO e lanca-o (todas as validacoes usam este procedimento)
CREATE OR REPLACE PROCEDURE SP_ERRO (
    p_origem   IN VARCHAR2,
    p_codigo   IN NUMBER,
    p_mensagem IN VARCHAR2
) IS
    -- transacao propria: o COMMIT abaixo so grava o log, e o log fica gravado
    -- mesmo que a operacao que falhou seja desfeita com ROLLBACK
    PRAGMA AUTONOMOUS_TRANSACTION;
BEGIN
    INSERT INTO LOG_ERRO (origem, codigo_erro, mensagem)
    VALUES (SUBSTR(NVL(p_origem, 'DESCONHECIDA'), 1, 100), p_codigo, SUBSTR(NVL(p_mensagem, '-'), 1, 4000));
    COMMIT;
    RAISE_APPLICATION_ERROR(p_codigo, SUBSTR(p_mensagem, 1, 2000));
END;
/

-- Chamado no WHEN OTHERS de todos os procedimentos
CREATE OR REPLACE PROCEDURE SP_TRATAR_EXCECAO (
    p_origem   IN VARCHAR2,
    p_codigo   IN NUMBER, -- SQLCODE (erros do Oracle sao negativos: -1 = ORA-00001)
    p_mensagem IN VARCHAR2 -- SQLERRM
) IS
BEGIN
    -- erro nosso: ja foi registado no log, so volta a ser lancado
    IF p_codigo BETWEEN -20999 AND -20000 THEN
        RAISE_APPLICATION_ERROR(p_codigo, SUBSTR(p_mensagem, 12));
    END IF;

    -- ORA-00001: valor duplicado (UNIQUE ou PK)
    IF p_codigo = -1 THEN
        SP_ERRO(p_origem, -20007, 'Valor duplicado: ja existe um registo com estes dados.');   -- valor duplicado (UNIQUE/PK)
    END IF;

    -- qualquer outro erro do Oracle (ex: -1400 NOT NULL, -2290 CHECK, -2291 FK)
    SP_ERRO(p_origem, -20099, 'Erro inesperado: ' || p_mensagem);   -- erro inesperado do Oracle
END;
/


-- FUNCOES DE CONVERSAO
-- Lista em maiusculas e sem espacos nas pontas
CREATE OR REPLACE FUNCTION FN_NORMALIZAR (p_lista IN T_LISTA) RETURN T_LISTA IS
    v_lista T_LISTA := p_lista;
BEGIN
    IF v_lista IS NOT NULL THEN
        FOR i IN 1 .. v_lista.COUNT LOOP
            v_lista(i) := UPPER(TRIM(v_lista(i)));
        END LOOP;
    END IF;
    RETURN v_lista;
END;
/

-- Posicao de um texto na lista (0 se nao existir)
CREATE OR REPLACE FUNCTION FN_POSICAO (p_lista IN T_LISTA, p_valor IN VARCHAR2) RETURN NUMBER IS
BEGIN
    IF p_lista IS NOT NULL THEN
        FOR i IN 1 .. p_lista.COUNT LOOP
            IF UPPER(TRIM(p_lista(i))) = UPPER(TRIM(p_valor)) THEN
                RETURN i;
            END IF;
        END LOOP;
    END IF;
    RETURN 0;
END;
/

-- Texto para numero. NULL se nao for numero
CREATE OR REPLACE FUNCTION FN_TEXTO_PARA_NUMERO (p_texto IN VARCHAR2) RETURN NUMBER IS
    v_decimal VARCHAR2(1);
BEGIN
    -- separador decimal da sessao
    SELECT SUBSTR(value, 1, 1) INTO v_decimal
    FROM NLS_SESSION_PARAMETERS
    WHERE parameter = 'NLS_NUMERIC_CHARACTERS';

    RETURN TO_NUMBER(REPLACE(REPLACE(TRIM(p_texto), ',', v_decimal), '.', v_decimal));
EXCEPTION
    WHEN OTHERS THEN
        RETURN NULL; -- nao e um numero
END;
/

-- Texto para data. NULL se invalida
CREATE OR REPLACE FUNCTION FN_TEXTO_PARA_DATA (p_texto IN VARCHAR2) RETURN DATE IS
BEGIN
    IF LENGTH(TRIM(p_texto)) = 10 THEN
        RETURN TO_DATE(TRIM(p_texto), 'YYYY-MM-DD');
    ELSE
        RETURN TO_DATE(TRIM(p_texto), 'YYYY-MM-DD HH24:MI:SS');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        RETURN NULL; -- nao e uma data valida
END;
/

-- Escreve o valor como texto SQL, conforme o tipo da coluna
CREATE OR REPLACE FUNCTION FN_VALOR_SQL (p_tipo IN VARCHAR2, p_valor IN VARCHAR2) RETURN VARCHAR2 IS
BEGIN
    IF p_valor IS NULL THEN
        RETURN 'NULL';
    ELSIF p_tipo = 'NUMBER' THEN
        -- TM9 = numero sem formatacao; separador decimal sempre o ponto
        RETURN NVL(TO_CHAR(FN_TEXTO_PARA_NUMERO(p_valor), 'TM9', 'NLS_NUMERIC_CHARACTERS=''.,'''), 'NULL');
    ELSIF p_tipo = 'DATE' THEN
        RETURN 'TO_DATE(''' || TO_CHAR(FN_TEXTO_PARA_DATA(p_valor), 'YYYY-MM-DD HH24:MI:SS')
               || ''', ''YYYY-MM-DD HH24:MI:SS'')';
    ELSIF p_tipo LIKE 'TIMESTAMP%' THEN
        RETURN 'TO_TIMESTAMP(''' || TO_CHAR(FN_TEXTO_PARA_DATA(p_valor), 'YYYY-MM-DD HH24:MI:SS')
               || ''', ''YYYY-MM-DD HH24:MI:SS'')';
    ELSE
        -- plicas duplicadas: impede SQL injection
        RETURN '''' || REPLACE(p_valor, '''', '''''') || '''';
    END IF;
END;
/
