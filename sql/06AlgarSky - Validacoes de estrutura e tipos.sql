-- 06 - Validacoes da camada 1 (tabela, colunas e tipos)

-- Tipo de dados de uma coluna (NUMBER, VARCHAR2, DATE, ...). NULL se não existir.
CREATE OR REPLACE FUNCTION FN_TIPO_COLUNA (p_tabela IN VARCHAR2, p_coluna IN VARCHAR2) RETURN VARCHAR2 IS
    v_tipo VARCHAR2(100);
BEGIN
    SELECT data_type INTO v_tipo
    FROM USER_TAB_COLUMNS
    WHERE table_name = p_tabela AND column_name = p_coluna;
    RETURN v_tipo;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RETURN NULL;
END;
/

-- Indica se a coluna faz parte da chave primária da tabela.
CREATE OR REPLACE FUNCTION FN_E_COLUNA_PK (p_tabela IN VARCHAR2, p_coluna IN VARCHAR2) RETURN BOOLEAN IS
    v_total NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_total
    FROM USER_CONSTRAINTS uc
    JOIN USER_CONS_COLUMNS cc ON cc.constraint_name = uc.constraint_name
    WHERE uc.table_name = p_tabela
      AND uc.constraint_type = 'P'
      AND cc.column_name = p_coluna;
    RETURN v_total > 0;
END;
/

-- Nome da coluna da PK quando a PK tem uma só coluna (NULL nas PK compostas).
-- Serve para devolver o id gerado no INSERT.
CREATE OR REPLACE FUNCTION FN_COLUNA_PK (p_tabela IN VARCHAR2) RETURN VARCHAR2 IS
    v_coluna VARCHAR2(128);
    v_total  NUMBER;
BEGIN
    SELECT MAX(cc.column_name), COUNT(*) INTO v_coluna, v_total
    FROM USER_CONSTRAINTS uc
    JOIN USER_CONS_COLUMNS cc ON cc.constraint_name = uc.constraint_name
    WHERE uc.table_name = p_tabela
      AND uc.constraint_type = 'P';

    IF v_total = 1 THEN
        RETURN v_coluna;
    END IF;
    RETURN NULL;
END;
/

-- A tabela existe, as listas são válidas e todas as colunas existem.
CREATE OR REPLACE PROCEDURE SP_VALIDAR_TABELA_COLUNAS (
    p_origem  IN VARCHAR2,
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA,
    p_valores IN T_LISTA
) IS
    v_total NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_total FROM USER_TABLES WHERE table_name = p_tabela;
    IF v_total = 0 THEN
        SP_ERRO(p_origem, -20001, 'A tabela ' || p_tabela || ' nao existe.');
    END IF;

    IF p_colunas IS NULL OR p_valores IS NULL OR p_colunas.COUNT = 0 THEN
        SP_ERRO(p_origem, -20001, 'Tem de indicar pelo menos uma coluna e o respetivo valor.');
    END IF;

    IF p_colunas.COUNT <> p_valores.COUNT THEN
        SP_ERRO(p_origem, -20001, 'Foram indicadas ' || p_colunas.COUNT || ' colunas e '
                || p_valores.COUNT || ' valores (tem de ser o mesmo numero).');
    END IF;

    FOR i IN 1 .. p_colunas.COUNT LOOP
        SELECT COUNT(*) INTO v_total
        FROM USER_TAB_COLUMNS
        WHERE table_name = p_tabela AND column_name = p_colunas(i);

        IF v_total = 0 THEN
            SP_ERRO(p_origem, -20001, 'A coluna ' || p_colunas(i) || ' nao existe na tabela ' || p_tabela || '.');
        END IF;

        IF FN_POSICAO(p_colunas, p_colunas(i)) <> i THEN
            SP_ERRO(p_origem, -20001, 'A coluna ' || p_colunas(i) || ' foi indicada mais do que uma vez.');
        END IF;
    END LOOP;
END;
/

-- Cada valor é compatível com o tipo da coluna (número, data, tamanho do
-- texto) e não há valores nulos em colunas NOT NULL
CREATE OR REPLACE PROCEDURE SP_VALIDAR_TIPOS (
    p_origem  IN VARCHAR2,
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA,
    p_valores IN T_LISTA
) IS
    v_tipo     VARCHAR2(100);
    v_tamanho  NUMBER;
    v_precisao NUMBER;
    v_escala   NUMBER;
    v_nulo     VARCHAR2(1);
    v_numero   NUMBER;
BEGIN
    FOR i IN 1 .. p_colunas.COUNT LOOP
        SELECT data_type, char_length, data_precision, data_scale, nullable
        INTO v_tipo, v_tamanho, v_precisao, v_escala, v_nulo
        FROM USER_TAB_COLUMNS
        WHERE table_name = p_tabela AND column_name = p_colunas(i);

        IF p_valores(i) IS NULL THEN
            IF v_nulo = 'N' THEN
                SP_ERRO(p_origem, -20002, 'A coluna ' || p_colunas(i) || ' e obrigatoria (NOT NULL) e nao pode ficar vazia.');
            END IF;

        ELSIF v_tipo = 'NUMBER' THEN
            v_numero := FN_TEXTO_PARA_NUMERO(p_valores(i));
            IF v_numero IS NULL THEN
                SP_ERRO(p_origem, -20003, 'O valor "' || p_valores(i) || '" da coluna ' || p_colunas(i)
                        || ' nao e um numero valido.');
            END IF;
            -- ex: NUMBER(4) aceita no máximo 9999 ; NUMBER(10,2) aceita no máximo 99999999.99
            IF v_precisao IS NOT NULL AND ABS(v_numero) >= POWER(10, v_precisao - NVL(v_escala, 0)) THEN
                SP_ERRO(p_origem, -20003, 'O valor ' || p_valores(i) || ' e demasiado grande para a coluna '
                        || p_colunas(i) || ' (NUMBER(' || v_precisao || ',' || NVL(v_escala, 0) || ')).');
            END IF;

        ELSIF v_tipo = 'DATE' OR v_tipo LIKE 'TIMESTAMP%' THEN
            IF FN_TEXTO_PARA_DATA(p_valores(i)) IS NULL THEN
                SP_ERRO(p_origem, -20003, 'O valor "' || p_valores(i) || '" da coluna ' || p_colunas(i)
                        || ' nao e uma data valida (use AAAA-MM-DD ou AAAA-MM-DD HH24:MI:SS).');
            END IF;

        ELSIF v_tipo IN ('VARCHAR2', 'CHAR') THEN
            IF LENGTH(p_valores(i)) > v_tamanho THEN
                SP_ERRO(p_origem, -20003, 'O texto da coluna ' || p_colunas(i) || ' tem ' || LENGTH(p_valores(i))
                        || ' caracteres, mas o maximo e ' || v_tamanho || '.');
            END IF;
        END IF;
    END LOOP;
END;
/

-- Foram indicadas todas as colunas obrigatórias
-- (NOT NULL, sem DEFAULT e que não são IDENTITY).
CREATE OR REPLACE PROCEDURE SP_VALIDAR_OBRIGATORIAS (
    p_origem  IN VARCHAR2,
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA
) IS
BEGIN
    FOR c IN (SELECT column_name
              FROM USER_TAB_COLUMNS
              WHERE table_name = p_tabela
                AND nullable = 'N'
                AND default_length IS NULL
                AND identity_column = 'NO'
              ORDER BY column_id) LOOP
        IF FN_POSICAO(p_colunas, c.column_name) = 0 THEN
            SP_ERRO(p_origem, -20002, 'Falta a coluna obrigatoria ' || c.column_name
                    || ' (NOT NULL e sem DEFAULT) na tabela ' || p_tabela || '.');
        END IF;
    END LOOP;
END;
/
