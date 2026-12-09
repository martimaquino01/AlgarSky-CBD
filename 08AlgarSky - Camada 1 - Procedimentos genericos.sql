-- 08 - Camada 1: SP_TABELA_INSERIR, SP_TABELA_ATUALIZAR e SP_TABELA_REMOVER
CREATE OR REPLACE PROCEDURE SP_TABELA_INSERIR (
    p_tabela  IN  VARCHAR2,
    p_colunas IN  T_LISTA,
    p_valores IN  T_LISTA,
    p_id      OUT NUMBER
) IS
    v_tabela    VARCHAR2(128)   := SUBSTR(UPPER(TRIM(p_tabela)), 1, 128);
    v_origem    VARCHAR2(100)   := SUBSTR('SP_TABELA_INSERIR(' || UPPER(TRIM(p_tabela)) || ')', 1, 100);
    v_colunas   T_LISTA         := FN_NORMALIZAR(p_colunas);
    v_linha     VARCHAR2(32767);
    v_lista_col VARCHAR2(32767);
    v_lista_val VARCHAR2(32767);
    v_coluna_pk VARCHAR2(128);
    v_sql       VARCHAR2(32767);
BEGIN
    -- Validações
    SP_VALIDAR_TABELA_COLUNAS(v_origem, v_tabela, v_colunas, p_valores);
    SP_VALIDAR_TIPOS(v_origem, v_tabela, v_colunas, p_valores);
    SP_VALIDAR_OBRIGATORIAS(v_origem, v_tabela, v_colunas);
    SP_VALIDAR_FK(v_origem, v_tabela, v_colunas, p_valores);

    v_linha := FN_SQL_LINHA(v_tabela, v_colunas, p_valores, NULL);
    SP_VALIDAR_CHECK(v_origem, v_tabela, v_linha);
    SP_VALIDAR_UNIQUE(v_origem, v_tabela, v_colunas, v_linha, 'INSERT');

    -- Construir o INSERT: INSERT INTO tabela (c1, c2) VALUES (v1, v2)
    FOR i IN 1 .. v_colunas.COUNT LOOP
        IF i > 1 THEN
            v_lista_col := v_lista_col || ', ';
            v_lista_val := v_lista_val || ', ';
        END IF;
        v_lista_col := v_lista_col || v_colunas(i);
        v_lista_val := v_lista_val || FN_VALOR_SQL(FN_TIPO_COLUNA(v_tabela, v_colunas(i)), p_valores(i));
    END LOOP;
    v_sql := 'INSERT INTO ' || v_tabela || ' (' || v_lista_col || ') VALUES (' || v_lista_val || ')';

    -- Executar. Se a PK tiver uma só coluna, devolve o id do novo registo.
    v_coluna_pk := FN_COLUNA_PK(v_tabela);
    IF v_coluna_pk IS NOT NULL THEN
        EXECUTE IMMEDIATE v_sql || ' RETURNING ' || v_coluna_pk || ' INTO :id' RETURNING INTO p_id;
    ELSE
        EXECUTE IMMEDIATE v_sql;
        p_id := NULL;
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        SP_TRATAR_EXCECAO(v_origem, SQLCODE, SQLERRM);
END;
/

-- Atualiza um registo. As colunas da PK identificam o registo (WHERE) e as
-- restantes colunas são alteradas (SET).
CREATE OR REPLACE PROCEDURE SP_TABELA_ATUALIZAR (
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA,
    p_valores IN T_LISTA
) IS
    v_tabela   VARCHAR2(128)   := SUBSTR(UPPER(TRIM(p_tabela)), 1, 128);
    v_origem   VARCHAR2(100)   := SUBSTR('SP_TABELA_ATUALIZAR(' || UPPER(TRIM(p_tabela)) || ')', 1, 100);
    v_colunas  T_LISTA         := FN_NORMALIZAR(p_colunas);
    v_condicao VARCHAR2(4000);
    v_linha    VARCHAR2(32767);
    v_set      VARCHAR2(32767);
BEGIN
    -- Validações
    SP_VALIDAR_TABELA_COLUNAS(v_origem, v_tabela, v_colunas, p_valores);
    SP_VALIDAR_TIPOS(v_origem, v_tabela, v_colunas, p_valores);

    v_condicao := FN_CONDICAO_PK(v_origem, v_tabela, v_colunas, p_valores);
    SP_VALIDAR_REGISTO_EXISTE(v_origem, v_tabela, v_condicao);
    SP_VALIDAR_FK(v_origem, v_tabela, v_colunas, p_valores);

    v_linha := FN_SQL_LINHA(v_tabela, v_colunas, p_valores, v_condicao);
    SP_VALIDAR_CHECK(v_origem, v_tabela, v_linha);
    SP_VALIDAR_UNIQUE(v_origem, v_tabela, v_colunas, v_linha, 'UPDATE');

    -- Construir o SET apenas com as colunas que não fazem parte da PK
    FOR i IN 1 .. v_colunas.COUNT LOOP
        IF NOT FN_E_COLUNA_PK(v_tabela, v_colunas(i)) THEN
            IF v_set IS NOT NULL THEN
                v_set := v_set || ', ';
            END IF;
            v_set := v_set || v_colunas(i) || ' = '
                     || FN_VALOR_SQL(FN_TIPO_COLUNA(v_tabela, v_colunas(i)), p_valores(i));
        END IF;
    END LOOP;

    IF v_set IS NULL THEN
        SP_ERRO(v_origem, -20001, 'Nao foi indicada nenhuma coluna para alterar (apenas a chave primaria).');
    END IF;

    -- Executar: UPDATE tabela SET c1 = v1 WHERE pk = valor
    EXECUTE IMMEDIATE 'UPDATE ' || v_tabela || ' SET ' || v_set || ' WHERE ' || v_condicao;
EXCEPTION
    WHEN OTHERS THEN
        SP_TRATAR_EXCECAO(v_origem, SQLCODE, SQLERRM);
END;
/

-- Remove um registo identificado pela PK (as outras colunas são ignoradas).
CREATE OR REPLACE PROCEDURE SP_TABELA_REMOVER (
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA,
    p_valores IN T_LISTA
) IS
    v_tabela   VARCHAR2(128)   := SUBSTR(UPPER(TRIM(p_tabela)), 1, 128);
    v_origem   VARCHAR2(100)   := SUBSTR('SP_TABELA_REMOVER(' || UPPER(TRIM(p_tabela)) || ')', 1, 100);
    v_colunas  T_LISTA         := FN_NORMALIZAR(p_colunas);
    v_condicao VARCHAR2(4000);
BEGIN
    -- Validações
    SP_VALIDAR_TABELA_COLUNAS(v_origem, v_tabela, v_colunas, p_valores);
    SP_VALIDAR_TIPOS(v_origem, v_tabela, v_colunas, p_valores);

    v_condicao := FN_CONDICAO_PK(v_origem, v_tabela, v_colunas, p_valores);
    SP_VALIDAR_REGISTO_EXISTE(v_origem, v_tabela, v_condicao);
    SP_VALIDAR_DEPENDENTES(v_origem, v_tabela, v_condicao);

    -- Executar: DELETE FROM tabela WHERE pk = valor
    EXECUTE IMMEDIATE 'DELETE FROM ' || v_tabela || ' WHERE ' || v_condicao;
EXCEPTION
    WHEN OTHERS THEN
        SP_TRATAR_EXCECAO(v_origem, SQLCODE, SQLERRM);
END;
/
