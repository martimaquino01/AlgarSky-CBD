-- 20 - Otimizacoes de desempenho: particoes, indices e hints (Fase 3)
-- Para cada caso mostramos o EXPLAIN PLAN antes e depois e o tempo medio das
-- duas versoes. Correr depois do script 19 (ja com o expurgo feito).
SET SERVEROUTPUT ON SIZE UNLIMITED
SET LINESIZE 200
SET PAGESIZE 200

-- Atualiza as estatisticas para o otimizador conhecer o tamanho real das tabelas
BEGIN
    DBMS_STATS.GATHER_SCHEMA_STATS(USER);
END;
/

-- Mede o tempo medio de uma consulta em milissegundos (corre p_vezes depois de aquecer a cache)
CREATE OR REPLACE PROCEDURE SP_MEDIR_CONSULTA (
    p_descricao IN VARCHAR2,
    p_sql       IN VARCHAR2,
    p_vezes     IN NUMBER DEFAULT 10
) IS
    v_inicio TIMESTAMP;
    v_tempo  INTERVAL DAY TO SECOND;
    v_linhas NUMBER;
BEGIN
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM (' || p_sql || ')' INTO v_linhas;
    v_inicio := SYSTIMESTAMP;
    FOR i IN 1 .. p_vezes LOOP
        EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM (' || p_sql || ')' INTO v_linhas;
    END LOOP;
    v_tempo := SYSTIMESTAMP - v_inicio;
    DBMS_OUTPUT.PUT_LINE(RPAD(p_descricao, 50) || ': '
        || TO_CHAR((EXTRACT(MINUTE FROM v_tempo) * 60 + EXTRACT(SECOND FROM v_tempo)) * 1000 / p_vezes, 'FM99990.00')
        || ' ms por execucao (' || v_linhas || ' linhas)');
END;
/


-- ===========================================================================
-- 1. PARTICIONAMENTO (RANGE)
-- EVENTO_SISTEMA esta particionada por datas (meses de 2026 + anos anteriores)
-- e EVENTO_SISTEMA_HIST por ano (script 03). Comparamos com uma copia normal.
-- ===========================================================================
PROMPT >>> 1. Particoes RANGE em EVENTO_SISTEMA e EVENTO_SISTEMA_HIST
SELECT table_name, COUNT(*) AS particoes, SUM(num_rows) AS linhas
FROM USER_TAB_PARTITIONS
WHERE table_name IN ('EVENTO_SISTEMA', 'EVENTO_SISTEMA_HIST')
GROUP BY table_name;

-- Copia temporaria sem particoes para comparar (apagada logo a seguir)
BEGIN
    EXECUTE IMMEDIATE 'DROP TABLE EVENTO_SEM_PARTICOES PURGE';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -942 THEN
            RAISE;
        END IF;
END;
/
CREATE TABLE EVENTO_SEM_PARTICOES TABLESPACE ts_algarsky_hist AS
SELECT * FROM EVENTO_SISTEMA;
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'EVENTO_SEM_PARTICOES');

-- Consulta de teste: eventos do mes passado agrupados por tipo (RR06 por periodo)
PROMPT >>> 1a. Sem particoes: le a tabela inteira (TABLE ACCESS FULL)
EXPLAIN PLAN SET STATEMENT_ID = 'P_SEM' FOR
SELECT tipo_evento, COUNT(*)
FROM EVENTO_SEM_PARTICOES
WHERE data_evento >= ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -1) AND data_evento < TRUNC(SYSDATE, 'MM')
GROUP BY tipo_evento;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'P_SEM', 'TYPICAL'));

PROMPT >>> 1b. Com particoes: partition pruning (so le a particao do mes - PARTITION RANGE ITERATOR)
EXPLAIN PLAN SET STATEMENT_ID = 'P_COM' FOR
SELECT tipo_evento, COUNT(*)
FROM EVENTO_SISTEMA
WHERE data_evento >= ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -1) AND data_evento < TRUNC(SYSDATE, 'MM')
GROUP BY tipo_evento;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'P_COM', 'TYPICAL'));

BEGIN
    SP_MEDIR_CONSULTA('Eventos do mes passado - sem particoes',
        'SELECT tipo_evento, COUNT(*) FROM EVENTO_SEM_PARTICOES
          WHERE data_evento >= ADD_MONTHS(TRUNC(SYSDATE, ''MM''), -1) AND data_evento < TRUNC(SYSDATE, ''MM'')
          GROUP BY tipo_evento');
    SP_MEDIR_CONSULTA('Eventos do mes passado - com particoes',
        'SELECT tipo_evento, COUNT(*) FROM EVENTO_SISTEMA
          WHERE data_evento >= ADD_MONTHS(TRUNC(SYSDATE, ''MM''), -1) AND data_evento < TRUNC(SYSDATE, ''MM'')
          GROUP BY tipo_evento');
END;
/

DROP TABLE EVENTO_SEM_PARTICOES PURGE;


-- ===========================================================================
-- 2. INDICES (4 tipos dados em aula: B-tree, composto, bitmap e function-based)
-- ===========================================================================
-- Limpa os indices desta fase e garante que idx_fk_bilhete_voo existe,
-- para o script poder ser corrido varias vezes sem erro
DECLARE
    TYPE t_lista_idx IS TABLE OF VARCHAR2(50);
    v_indices t_lista_idx := t_lista_idx('IDX_EVENTO_DATA', 'IDX_BILHETE_VOO_ESTADO',
                                         'IDX_HIST_TIPO_EVENTO', 'IDX_EVENTO_DIA');
    v_total   NUMBER;
BEGIN
    FOR i IN 1 .. v_indices.COUNT LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP INDEX ' || v_indices(i);
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE != -1418 THEN
                    RAISE;
                END IF;
        END;
    END LOOP;

    SELECT COUNT(*) INTO v_total FROM USER_INDEXES WHERE index_name = 'IDX_FK_BILHETE_VOO';
    IF v_total = 0 THEN
        EXECUTE IMMEDIATE 'CREATE INDEX idx_fk_bilhete_voo ON BILHETE (id_voo) TABLESPACE ts_algarsky_idx';
    END IF;
END;
/

-- ---------------------------------------------------------------------------
-- 2.1 Indice B-tree: EVENTO_SISTEMA (data_evento)
-- Acelera a consulta das ultimas 100 operacoes (RR06).
-- ---------------------------------------------------------------------------
PROMPT >>> 2.1 ANTES do indice B-tree (data_evento)
EXPLAIN PLAN SET STATEMENT_ID = 'I1_ANTES' FOR
SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA
ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I1_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ultimos 100 eventos - sem indice', 'SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY');

CREATE INDEX idx_evento_data ON EVENTO_SISTEMA (data_evento) TABLESPACE ts_algarsky_idx;

PROMPT >>> 2.1 DEPOIS do indice B-tree: percorre o indice do fim para o inicio e para nos 100
EXPLAIN PLAN SET STATEMENT_ID = 'I1_DEPOIS' FOR
SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA
ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I1_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ultimos 100 eventos - com indice', 'SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY');

-- ---------------------------------------------------------------------------
-- 2.2 Indice composto: BILHETE (id_voo, estado)
-- Usado para contar lugares ocupados de um voo (FN_TAXA_OCUPACAO e SP_EMITIR_BILHETE).
-- Com as duas colunas no indice, o Oracle responde sem precisar de ler a tabela.
-- ---------------------------------------------------------------------------
PROMPT >>> 2.2 ANTES do indice composto
EXPLAIN PLAN SET STATEMENT_ID = 'I2_ANTES' FOR
SELECT COUNT(*) FROM BILHETE WHERE id_voo = 100 AND estado <> 'CANCELADO';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I2_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ocupacao dos 3200 voos - sem indice composto', 'SELECT SUM(FN_TAXA_OCUPACAO(id_voo)) AS total FROM VOO', 3);

CREATE INDEX idx_bilhete_voo_estado ON BILHETE (id_voo, estado) TABLESPACE ts_algarsky_idx;

PROMPT >>> 2.2 DEPOIS do indice composto (responde so pelo indice)
EXPLAIN PLAN SET STATEMENT_ID = 'I2_DEPOIS' FOR
SELECT COUNT(*) FROM BILHETE WHERE id_voo = 100 AND estado <> 'CANCELADO';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I2_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ocupacao dos 3200 voos - com indice composto', 'SELECT SUM(FN_TAXA_OCUPACAO(id_voo)) AS total FROM VOO', 3);

-- Como o indice composto comeca por id_voo, ja cobre a FK e podemos remover idx_fk_bilhete_voo
DROP INDEX idx_fk_bilhete_voo;

-- ---------------------------------------------------------------------------
-- 2.3 Indice bitmap: EVENTO_SISTEMA_HIST (tipo_evento), LOCAL (um por particao)
-- Boa escolha no historico: baixa cardinalidade (8 tipos) e quase sem escrita.
-- Nao colocamos em EVENTO_SISTEMA porque la ha muitos INSERTs concorrentes.
-- ---------------------------------------------------------------------------
PROMPT >>> 2.3 ANTES do indice bitmap (le todas as particoes do historico)
EXPLAIN PLAN SET STATEMENT_ID = 'I3_ANTES' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = 'CANCELAR_RESERVA';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I3_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Cancelamentos no historico - sem bitmap', 'SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = ''CANCELAR_RESERVA''');

CREATE BITMAP INDEX idx_hist_tipo_evento ON EVENTO_SISTEMA_HIST (tipo_evento) LOCAL TABLESPACE ts_algarsky_idx;

PROMPT >>> 2.3 DEPOIS do indice bitmap (conta diretamente no bitmap)
EXPLAIN PLAN SET STATEMENT_ID = 'I3_DEPOIS' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = 'CANCELAR_RESERVA';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I3_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Cancelamentos no historico - com bitmap', 'SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = ''CANCELAR_RESERVA''');

-- ---------------------------------------------------------------------------
-- 2.4 Indice function-based: EVENTO_SISTEMA (TRUNC(data_evento)) -> NAO FICA
-- Se a consulta usar TRUNC(data_evento) no WHERE, este indice ajuda.
-- Mas se reescrevermos o WHERE como intervalo de datas, ja usa idx_evento_data
-- com o mesmo custo, sem precisar de manter mais um indice.
-- ---------------------------------------------------------------------------
PROMPT >>> 2.4 ANTES do indice function-based (TRUNC impede o uso normal de idx_evento_data)
EXPLAIN PLAN SET STATEMENT_ID = 'I4_ANTES' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE TRUNC(data_evento) = TRUNC(SYSDATE) - 1;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I4_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Eventos de ontem (TRUNC) - sem indice', 'SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE TRUNC(data_evento) = TRUNC(SYSDATE) - 1');

CREATE INDEX idx_evento_dia ON EVENTO_SISTEMA (TRUNC(data_evento)) TABLESPACE ts_algarsky_idx;
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'EVENTO_SISTEMA');

PROMPT >>> 2.4 DEPOIS do indice function-based
EXPLAIN PLAN SET STATEMENT_ID = 'I4_DEPOIS' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE TRUNC(data_evento) = TRUNC(SYSDATE) - 1;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I4_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Eventos de ontem (TRUNC) - com indice', 'SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE TRUNC(data_evento) = TRUNC(SYSDATE) - 1');

PROMPT >>> 2.4 Alternativa sem indice extra: evitar funcao no WHERE usando intervalo de datas
EXPLAIN PLAN SET STATEMENT_ID = 'I4_INTERVALO' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE data_evento >= TRUNC(SYSDATE) - 1 AND data_evento < TRUNC(SYSDATE);
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I4_INTERVALO', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Eventos de ontem (intervalo) - sem indice FB', 'SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE data_evento >= TRUNC(SYSDATE) - 1 AND data_evento < TRUNC(SYSDATE)');

-- Decisao: apagamos o indice function-based porque nao compensa o custo de manutencao
DROP INDEX idx_evento_dia;


-- ===========================================================================
-- 3. HINTS (todos os hints usados sao dos slides da disciplina)
-- ===========================================================================
-- ---------------------------------------------------------------------------
-- 3.1 FULL(e): consulta do historico no frontend (RR06).
-- Sem hint, o otimizador escolhe idx_evento_pesquisa e faz muitas leituras por
-- ROWID. Com FULL(e), le as particoes seguidas e acaba por ser muito mais rapido.
-- ---------------------------------------------------------------------------
PROMPT >>> 3.1 Sem hint (usa idx_evento_pesquisa + TABLE ACCESS BY GLOBAL INDEX ROWID)
EXPLAIN PLAN SET STATEMENT_ID = 'H1_SEM' FOR
SELECT e.id_evento, e.data_evento, u.email, e.tipo_evento, e.descricao
FROM EVENTO_SISTEMA e JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
WHERE (:email IS NULL OR u.email = LOWER(:email)) AND (:tipo IS NULL OR e.tipo_evento = :tipo)
  AND (:de IS NULL OR e.data_evento >= TO_DATE(:de, 'YYYY-MM-DD'))
  AND (:ate IS NULL OR e.data_evento < TO_DATE(:ate, 'YYYY-MM-DD') + 1)
ORDER BY e.data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H1_SEM', 'BASIC +COST'));

PROMPT >>> 3.1 Com o hint FULL(e) (leitura sequencial das particoes)
EXPLAIN PLAN SET STATEMENT_ID = 'H1_COM' FOR
SELECT /*+ FULL(e) */ e.id_evento, e.data_evento, u.email, e.tipo_evento, e.descricao
FROM EVENTO_SISTEMA e JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
WHERE (:email IS NULL OR u.email = LOWER(:email)) AND (:tipo IS NULL OR e.tipo_evento = :tipo)
  AND (:de IS NULL OR e.data_evento >= TO_DATE(:de, 'YYYY-MM-DD'))
  AND (:ate IS NULL OR e.data_evento < TO_DATE(:ate, 'YYYY-MM-DD') + 1)
ORDER BY e.data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H1_COM', 'BASIC +COST'));

-- Medicao real com cursor (sem filtros e filtrado por email)
DECLARE
    v_sql    VARCHAR2(1000) := 'SELECT HINT e.id_evento, e.data_evento, u.email, e.tipo_evento, e.descricao
        FROM EVENTO_SISTEMA e JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
        WHERE (:email IS NULL OR u.email = LOWER(:email)) AND (:tipo IS NULL OR e.tipo_evento = :tipo)
          AND (:de IS NULL OR e.data_evento >= TO_DATE(:de, ''YYYY-MM-DD''))
          AND (:ate IS NULL OR e.data_evento < TO_DATE(:ate, ''YYYY-MM-DD'') + 1)
        ORDER BY e.data_evento DESC FETCH FIRST 100 ROWS ONLY';
    v_nulo   VARCHAR2(10);
    c        SYS_REFCURSOR;
    v_id     NUMBER;
    v_data   TIMESTAMP;
    v_email  VARCHAR2(150);
    v_tipo   VARCHAR2(60);
    v_desc   VARCHAR2(1000);
    v_inicio TIMESTAMP;
    v_tempo  INTERVAL DAY TO SECOND;

    PROCEDURE medir (p_descricao IN VARCHAR2, p_hint IN VARCHAR2, p_filtro_email IN VARCHAR2) IS
    BEGIN
        FOR i IN 0 .. 5 LOOP
            IF i = 1 THEN
                v_inicio := SYSTIMESTAMP;
            END IF;
            OPEN c FOR REPLACE(v_sql, 'HINT', p_hint)
                USING p_filtro_email, p_filtro_email, v_nulo, v_nulo, v_nulo, v_nulo, v_nulo, v_nulo;
            LOOP
                FETCH c INTO v_id, v_data, v_email, v_tipo, v_desc;
                EXIT WHEN c%NOTFOUND;
            END LOOP;
            CLOSE c;
        END LOOP;
        v_tempo := SYSTIMESTAMP - v_inicio;
        DBMS_OUTPUT.PUT_LINE(RPAD(p_descricao, 50) || ': '
            || TO_CHAR((EXTRACT(MINUTE FROM v_tempo) * 60 + EXTRACT(SECOND FROM v_tempo)) * 1000 / 5, 'FM99990.00')
            || ' ms por execucao');
    END;
BEGIN
    medir('Historico sem filtros - sem hint',      NULL,             NULL);
    medir('Historico sem filtros - com FULL(e)',   '/*+ FULL(e) */', NULL);
    medir('Historico de um utilizador - sem hint', NULL,             'ana.costa@email.pt');
    medir('Historico de um utilizador - com FULL', '/*+ FULL(e) */', 'ana.costa@email.pt');
END;
/

-- ---------------------------------------------------------------------------
-- 3.2 FIRST_ROWS(10): ultimos 10 logins com os dados do utilizador.
-- Sem hint (objetivo ALL_ROWS), o otimizador tende a ler e ordenar todos os
-- registos de LOGIN. Com FIRST_ROWS(10), percorre idx_evento_data de tras para
-- a frente e para mal encontra 10 linhas.
-- ---------------------------------------------------------------------------
PROMPT >>> 3.2 Sem hint (objetivo ALL_ROWS)
EXPLAIN PLAN SET STATEMENT_ID = 'H2_SEM' FOR
SELECT e.id_evento, e.data_evento, u.email, e.tipo_evento
FROM EVENTO_SISTEMA e
JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
WHERE e.tipo_evento = 'LOGIN'
ORDER BY e.data_evento DESC
FETCH FIRST 10 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H2_SEM', 'BASIC +COST'));

PROMPT >>> 3.2 Com o hint FIRST_ROWS(10) (otimiza para devolver depressa as 10 primeiras linhas)
EXPLAIN PLAN SET STATEMENT_ID = 'H2_COM' FOR
SELECT /*+ FIRST_ROWS(10) */ e.id_evento, e.data_evento, u.email, e.tipo_evento
FROM EVENTO_SISTEMA e
JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
WHERE e.tipo_evento = 'LOGIN'
ORDER BY e.data_evento DESC
FETCH FIRST 10 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H2_COM', 'BASIC +COST'));

DECLARE
    v_sql    VARCHAR2(600) := 'SELECT HINT e.id_evento, e.data_evento, u.email, e.tipo_evento
        FROM EVENTO_SISTEMA e
        JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
        WHERE e.tipo_evento = ''LOGIN''
        ORDER BY e.data_evento DESC
        FETCH FIRST 10 ROWS ONLY';
    c        SYS_REFCURSOR;
    v_id     NUMBER;
    v_data   TIMESTAMP;
    v_email  VARCHAR2(150);
    v_tipo   VARCHAR2(60);
    v_inicio TIMESTAMP;
    v_tempo  INTERVAL DAY TO SECOND;

    PROCEDURE medir (p_descricao IN VARCHAR2, p_hint IN VARCHAR2) IS
    BEGIN
        FOR i IN 0 .. 10 LOOP
            IF i = 1 THEN
                v_inicio := SYSTIMESTAMP;
            END IF;
            OPEN c FOR REPLACE(v_sql, 'HINT', p_hint);
            LOOP
                FETCH c INTO v_id, v_data, v_email, v_tipo;
                EXIT WHEN c%NOTFOUND;
            END LOOP;
            CLOSE c;
        END LOOP;
        v_tempo := SYSTIMESTAMP - v_inicio;
        DBMS_OUTPUT.PUT_LINE(RPAD(p_descricao, 50) || ': '
            || TO_CHAR((EXTRACT(MINUTE FROM v_tempo) * 60 + EXTRACT(SECOND FROM v_tempo)) * 1000 / 10, 'FM99990.00')
            || ' ms por execucao');
    END;
BEGIN
    medir('Ultimos 10 logins - sem hint',           NULL);
    medir('Ultimos 10 logins - com FIRST_ROWS(10)', '/*+ FIRST_ROWS(10) */');
END;
/

-- ---------------------------------------------------------------------------
-- 3.3 PARALLEL e APPEND (testados para justificar o expurgo)
-- PARALLEL: o Oracle Free nao tem execucao paralela (V$OPTION), logo e ignorado.
-- APPEND: fica no expurgo por ser direct-path insert e gerar muito menos undo.
-- ---------------------------------------------------------------------------
PROMPT >>> 3.3 Opcoes de paralelismo nesta edicao do Oracle
SELECT parameter, value FROM V$OPTION WHERE parameter IN ('Parallel execution', 'Parallel load');

PROMPT >>> 3.3 Plano com PARALLEL(h 4): sem operacoes PX na edicao Free
EXPLAIN PLAN SET STATEMENT_ID = 'H3_COM' FOR
SELECT /*+ PARALLEL(h 4) */ EXTRACT(YEAR FROM data_evento) AS ano, tipo_evento, COUNT(*)
FROM EVENTO_SISTEMA_HIST h
GROUP BY EXTRACT(YEAR FROM data_evento), tipo_evento;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H3_COM', 'BASIC'));

BEGIN
    SP_MEDIR_CONSULTA('Relatorio anual do historico - sem hint',
        'SELECT EXTRACT(YEAR FROM data_evento) AS ano, tipo_evento, COUNT(*) AS n
           FROM EVENTO_SISTEMA_HIST h GROUP BY EXTRACT(YEAR FROM data_evento), tipo_evento', 3);
    SP_MEDIR_CONSULTA('Relatorio anual do historico - com PARALLEL',
        'SELECT /*+ PARALLEL(h 4) */ EXTRACT(YEAR FROM data_evento) AS ano, tipo_evento, COUNT(*) AS n
           FROM EVENTO_SISTEMA_HIST h GROUP BY EXTRACT(YEAR FROM data_evento), tipo_evento', 3);
END;
/

BEGIN
    EXECUTE IMMEDIATE 'DROP TABLE TESTE_APPEND PURGE';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -942 THEN
            RAISE;
        END IF;
END;
/
CREATE TABLE TESTE_APPEND TABLESPACE ts_algarsky_hist AS
SELECT * FROM EVENTO_SISTEMA_HIST WHERE 1 = 0;

DECLARE
    v_inicio TIMESTAMP;
    v_tempo  INTERVAL DAY TO SECOND;
BEGIN
    v_inicio := SYSTIMESTAMP;
    INSERT INTO TESTE_APPEND SELECT * FROM EVENTO_SISTEMA_HIST;
    COMMIT;
    v_tempo := SYSTIMESTAMP - v_inicio;
    DBMS_OUTPUT.PUT_LINE(RPAD('Copiar o historico - sem hint', 50) || ': '
        || TO_CHAR((EXTRACT(MINUTE FROM v_tempo) * 60 + EXTRACT(SECOND FROM v_tempo)) * 1000, 'FM99990') || ' ms');

    EXECUTE IMMEDIATE 'TRUNCATE TABLE TESTE_APPEND';

    v_inicio := SYSTIMESTAMP;
    INSERT /*+ APPEND */ INTO TESTE_APPEND SELECT * FROM EVENTO_SISTEMA_HIST;
    COMMIT;
    v_tempo := SYSTIMESTAMP - v_inicio;
    DBMS_OUTPUT.PUT_LINE(RPAD('Copiar o historico - com APPEND', 50) || ': '
        || TO_CHAR((EXTRACT(MINUTE FROM v_tempo) * 60 + EXTRACT(SECOND FROM v_tempo)) * 1000, 'FM99990') || ' ms');
END;
/

DROP TABLE TESTE_APPEND PURGE;


-- Resumo final dos indices mantidos nesta fase
PROMPT >>> Indices da Fase 3 mantidos na base de dados
SELECT index_name, index_type, table_name, partitioned, tablespace_name
FROM USER_INDEXES
WHERE index_name IN ('IDX_EVENTO_DATA', 'IDX_BILHETE_VOO_ESTADO', 'IDX_HIST_TIPO_EVENTO')
ORDER BY index_name;
