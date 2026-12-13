-- Validacoes da camada 1 (PK, FK, CHECK, UNIQUE e dependentes)


-- Constrói a condição WHERE a partir da chave primária.
CREATE OR REPLACE FUNCTION FN_CONDICAO_PK (
    p_origem  IN VARCHAR2,
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA,
    p_valores IN T_LISTA
) RETURN VARCHAR2 IS
    v_condicao VARCHAR2(4000);
    v_pos      NUMBER;
BEGIN
    FOR c IN (
        SELECT cc.column_name, tc.data_type
            FROM USER_CONSTRAINTS uc
            JOIN USER_CONS_COLUMNS cc
                ON cc.constraint_name = uc.constraint_name
            JOIN USER_TAB_COLUMNS tc
                ON tc.table_name = cc.table_name
            AND tc.column_name = cc.column_name
            WHERE uc.table_name = p_tabela
                AND uc.constraint_type = 'P'
            ORDER BY cc.position
    ) LOOP
        v_pos := FN_POSICAO(p_colunas, c.column_name);
        IF v_pos = 0 THEN
            SP_ERRO(
                p_origem,
                -20004,
                'Falta indicar a chave primaria ' || c.column_name ||
                ' para identificar o registo de ' || p_tabela || '.'
            );
        END IF;

        IF v_condicao IS NOT NULL THEN
            v_condicao := v_condicao || ' AND ';
        END IF;
        v_condicao := v_condicao || c.column_name || ' = ' || FN_VALOR_SQL(c.data_type, p_valores(v_pos));
    END LOOP;

    IF v_condicao IS NULL THEN
        SP_ERRO(p_origem, -20004, 'A tabela ' || p_tabela || ' nao tem chave primaria.');
    END IF;
    RETURN v_condicao;
END;
/

-- o registo com aquela PK existe.
CREATE OR REPLACE PROCEDURE SP_VALIDAR_REGISTO_EXISTE (
    p_origem   IN VARCHAR2,
    p_tabela   IN VARCHAR2,
    p_condicao IN VARCHAR2
) IS
    v_total NUMBER;
BEGIN
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || p_tabela || ' WHERE ' || p_condicao
        INTO v_total;

    IF v_total = 0 THEN
        SP_ERRO(p_origem, -20004, 'Nao existe nenhum registo em ' || p_tabela || ' com ' || p_condicao || '.');
    END IF;
END;
/

-- cada FK indicada aponta para um registo que existe.
CREATE OR REPLACE PROCEDURE SP_VALIDAR_FK (
    p_origem  IN VARCHAR2,
    p_tabela  IN VARCHAR2,
    p_colunas IN T_LISTA,
    p_valores IN T_LISTA
) IS
    v_pos   NUMBER;
    v_total NUMBER;
BEGIN
    -- para cada coluna de FK: tabela e coluna referenciadas
    FOR r IN (
        SELECT fkc.column_name,
            tc.data_type,
            pk.table_name   AS tabela_ref,
            pkc.column_name AS coluna_ref
            FROM USER_CONSTRAINTS fk
            JOIN USER_CONS_COLUMNS fkc
                ON fkc.constraint_name = fk.constraint_name
            JOIN USER_CONSTRAINTS pk
                ON pk.constraint_name = fk.r_constraint_name
            JOIN USER_CONS_COLUMNS pkc
                ON pkc.constraint_name = pk.constraint_name
            AND pkc.position = fkc.position
            JOIN USER_TAB_COLUMNS tc
                ON tc.table_name = fk.table_name
            AND tc.column_name = fkc.column_name
            WHERE fk.table_name = p_tabela
            AND fk.constraint_type = 'R'
    ) LOOP
        v_pos := FN_POSICAO(p_colunas, r.column_name);

        IF v_pos > 0 AND p_valores(v_pos) IS NOT NULL THEN
            EXECUTE IMMEDIATE
                'SELECT COUNT(*) FROM ' || r.tabela_ref ||
                ' WHERE ' || r.coluna_ref || ' = ' || FN_VALOR_SQL(r.data_type, p_valores(v_pos))
                INTO v_total;

            IF v_total = 0 THEN
                SP_ERRO(
                    p_origem,
                    -20005,
                    'A coluna ' || r.column_name || ' aponta para um registo inexistente: nao existe ' ||
                    r.tabela_ref || ' com ' || r.coluna_ref || ' = ' || p_valores(v_pos) || '.'
                );
            END IF;
        END IF;
    END LOOP;
END;
/

-- Constrói uma consulta que devolve a "linha nova" (como ficaria o registo),
-- usada para testar os CHECK e os UNIQUE antes de escrever na tabela.
CREATE OR REPLACE FUNCTION FN_SQL_LINHA (
    p_tabela   IN VARCHAR2,
    p_colunas  IN T_LISTA,
    p_valores  IN T_LISTA,
    p_condicao IN VARCHAR2      -- NULL no INSERT; condição da PK no UPDATE
) RETURN VARCHAR2 IS
    v_sql VARCHAR2(32767);
    v_pos NUMBER;
BEGIN
    FOR c IN (
        SELECT column_name, data_type
          FROM USER_TAB_COLUMNS
         WHERE table_name = p_tabela
         ORDER BY column_id
    ) LOOP
        IF v_sql IS NOT NULL THEN
            v_sql := v_sql || ', ';
        END IF;

        v_pos := FN_POSICAO(p_colunas, c.column_name);
        IF v_pos > 0 THEN
            v_sql := v_sql || FN_VALOR_SQL(c.data_type, p_valores(v_pos)) || ' AS ' || c.column_name;
        ELSIF p_condicao IS NULL THEN
            v_sql := v_sql || 'NULL AS ' || c.column_name;
        ELSE
            v_sql := v_sql || c.column_name;
        END IF;
    END LOOP;

    IF p_condicao IS NULL THEN
        RETURN 'SELECT ' || v_sql || ' FROM DUAL';
    END IF;
    RETURN 'SELECT ' || v_sql || ' FROM ' || p_tabela || ' WHERE ' || p_condicao;
END;
/

-- 7) [INSERT/UPDATE] Todas as restrições CHECK da tabela são respeitadas.
--    A condição de cada CHECK é lida do dicionário e testada sobre a linha nova.
CREATE OR REPLACE PROCEDURE SP_VALIDAR_CHECK (
    p_origem    IN VARCHAR2,
    p_tabela    IN VARCHAR2,
    p_sql_linha IN VARCHAR2
) IS
    v_total NUMBER;
BEGIN
    FOR r IN (
        SELECT constraint_name, search_condition_vc AS condicao
          FROM USER_CONSTRAINTS
         WHERE table_name = p_tabela
           AND constraint_type = 'C'
           AND search_condition_vc NOT LIKE '"%" IS NOT NULL'   -- ignora os NOT NULL
    ) LOOP
        EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM (' || p_sql_linha || ') WHERE NOT (' || r.condicao || ')'
            INTO v_total;

        IF v_total > 0 THEN
            SP_ERRO(p_origem, -20006, 'A restricao ' || r.constraint_name || ' nao e respeitada: ' || r.condicao);
        END IF;
    END LOOP;
END;
/

-- 8) [INSERT/UPDATE] Os valores das restrições UNIQUE (e da PK no INSERT)
--    ainda não existem noutro registo da tabela.
CREATE OR REPLACE PROCEDURE SP_VALIDAR_UNIQUE (
    p_origem    IN VARCHAR2,
    p_tabela    IN VARCHAR2,
    p_colunas   IN T_LISTA,
    p_sql_linha IN VARCHAR2,
    p_operacao  IN VARCHAR2     -- 'INSERT' ou 'UPDATE'
) IS
    v_indicada BOOLEAN;
    v_condicao VARCHAR2(4000);
    v_nomes    VARCHAR2(4000);
    v_excluir  VARCHAR2(4000);
    v_sql      VARCHAR2(32767);
    v_total    NUMBER;
BEGIN
    -- No UPDATE, o próprio registo não conta como duplicado (é excluído pela PK)
    IF p_operacao = 'UPDATE' THEN
        FOR c IN (
            SELECT cc.column_name
                FROM USER_CONSTRAINTS uc
                JOIN USER_CONS_COLUMNS cc
                    ON cc.constraint_name = uc.constraint_name
             WHERE uc.table_name = p_tabela
               AND uc.constraint_type = 'P'
        ) LOOP
            IF v_excluir IS NOT NULL THEN
                v_excluir := v_excluir || ' AND ';
            END IF;
            v_excluir := v_excluir || 't.' || c.column_name || ' = n.' || c.column_name;
        END LOOP;
    END IF;

    FOR r IN (
        SELECT constraint_name
          FROM USER_CONSTRAINTS
         WHERE table_name = p_tabela
           AND (constraint_type = 'U' OR (constraint_type = 'P' AND p_operacao = 'INSERT'))
    ) LOOP
        v_indicada := FALSE;
        v_condicao := NULL;
        v_nomes    := NULL;

        FOR c IN (
            SELECT column_name
              FROM USER_CONS_COLUMNS
             WHERE constraint_name = r.constraint_name
             ORDER BY position
        ) LOOP
            IF FN_POSICAO(p_colunas, c.column_name) > 0 THEN
                v_indicada := TRUE;
            END IF;
            IF v_condicao IS NOT NULL THEN
                v_condicao := v_condicao || ' AND ';
                v_nomes    := v_nomes || ', ';
            END IF;
            v_condicao := v_condicao || 't.' || c.column_name || ' = n.' || c.column_name;
            v_nomes    := v_nomes || c.column_name;
        END LOOP;

        -- só se verifica a restrição se alguma das suas colunas foi indicada
        IF v_indicada THEN
            v_sql := 'SELECT COUNT(*) FROM ' || p_tabela || ' t, (' || p_sql_linha || ') n WHERE ' || v_condicao;
            IF v_excluir IS NOT NULL THEN
                v_sql := v_sql || ' AND NOT (' || v_excluir || ')';
            END IF;
            EXECUTE IMMEDIATE v_sql
                INTO v_total;

            IF v_total > 0 THEN
                SP_ERRO(
                    p_origem,
                    -20007,
                    'Valor duplicado em ' || p_tabela || ' (' || v_nomes ||
                    '): ja existe um registo com esse valor [' || r.constraint_name || '].'
                );
            END IF;
        END IF;
    END LOOP;
END;
/

-- Não existem registos noutras tabelas que dependam deste
CREATE OR REPLACE PROCEDURE SP_VALIDAR_DEPENDENTES (
    p_origem   IN VARCHAR2,
    p_tabela   IN VARCHAR2,
    p_condicao IN VARCHAR2
) IS
    v_total NUMBER;
BEGIN
    FOR r IN (
        SELECT fk.table_name   AS tabela_filha,
                fkc.column_name AS coluna_filha,
                pkc.column_name AS coluna_pai
        FROM USER_CONSTRAINTS fk
        JOIN USER_CONSTRAINTS pk
            ON pk.constraint_name = fk.r_constraint_name
        JOIN USER_CONS_COLUMNS fkc
            ON fkc.constraint_name = fk.constraint_name
        JOIN USER_CONS_COLUMNS pkc
            ON pkc.constraint_name = pk.constraint_name
        AND pkc.position = fkc.position
        WHERE pk.table_name = p_tabela
            AND fk.constraint_type = 'R'
            AND fk.delete_rule = 'NO ACTION'
    ) LOOP
        EXECUTE IMMEDIATE
            'SELECT COUNT(*) FROM ' || r.tabela_filha ||
            ' WHERE ' || r.coluna_filha || ' IN (SELECT ' || r.coluna_pai ||
            ' FROM ' || p_tabela || ' WHERE ' || p_condicao || ')'
            INTO v_total;

        IF v_total > 0 THEN
            SP_ERRO(
                p_origem,
                -20008,
                'Nao e possivel remover: existem ' || v_total || ' registo(s) em ' ||
                r.tabela_filha || ' que dependem deste registo de ' || p_tabela || '.'
            );
        END IF;
    END LOOP;
END;
/