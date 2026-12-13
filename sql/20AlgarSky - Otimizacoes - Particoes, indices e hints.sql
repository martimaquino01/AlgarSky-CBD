-- 20 - Fase 3: otimizacoes de desempenho (particoes, indices e hints)
-- Para cada otimizacao: plano de execucao ANTES (EXPLAIN PLAN), a alteracao,
-- plano DEPOIS e o tempo medio das duas versoes. Os resultados e a decisao
-- (manter ou nao) estao explicados no relatorio.
-- Executar depois do 19 (o indice bitmap e sobre o historico do expurgo).
SET SERVEROUTPUT ON SIZE UNLIMITED
SET LINESIZE 200
SET PAGESIZE 200

-- Estatisticas atualizadas: sem elas o otimizador nao sabe quantas linhas
-- tem cada tabela e pode escolher mal o plano.
BEGIN
    DBMS_STATS.GATHER_SCHEMA_STATS(USER);
END;
/

-- Mede o tempo medio de uma consulta (executada p_vezes) em milissegundos.
-- E usada para comparar cada consulta antes e depois de cada otimizacao.
-- SYSTIMESTAMP mede ao microssegundo (DBMS_UTILITY.GET_TIME so mede centesimos).
CREATE OR REPLACE PROCEDURE SP_MEDIR_CONSULTA (
    p_descricao IN VARCHAR2,
    p_sql       IN VARCHAR2,
    p_vezes     IN NUMBER DEFAULT 10
) IS
    v_inicio TIMESTAMP;
    v_tempo  INTERVAL DAY TO SECOND;
    v_linhas NUMBER;
BEGIN
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM (' || p_sql || ')' INTO v_linhas;   -- 1.a vez: aquece a cache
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
-- 1. PARTICIONAMENTO
-- EVENTO_SISTEMA esta particionada por mes (INTERVAL) e EVENTO_SISTEMA_HIST
-- por ano (script 03). Numa consulta por periodo o Oracle so le as particoes
-- desse periodo (partition pruning). Compara-se com uma copia sem particoes.
-- ===========================================================================
PROMPT >>> 1. Particoes criadas automaticamente (INTERVAL)
SELECT table_name, COUNT(*) AS particoes, SUM(num_rows) AS linhas
FROM USER_TAB_PARTITIONS
WHERE table_name IN ('EVENTO_SISTEMA', 'EVENTO_SISTEMA_HIST')
GROUP BY table_name;

-- copia sem particoes, so para a comparacao (apagada no fim da secao)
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

-- Consulta: eventos do mes passado por tipo (RR06 filtrado por periodo)
PROMPT >>> 1a. Sem particoes: le a tabela inteira (TABLE ACCESS FULL)
EXPLAIN PLAN SET STATEMENT_ID = 'P_SEM' FOR
SELECT tipo_evento, COUNT(*)
FROM EVENTO_SEM_PARTICOES
WHERE data_evento >= ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -1) AND data_evento < TRUNC(SYSDATE, 'MM')
GROUP BY tipo_evento;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'P_SEM', 'TYPICAL'));

PROMPT >>> 1b. Com particoes: so le a particao do mes (PARTITION RANGE SINGLE)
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
-- 2. INDICES (4 tipos: B-tree, composto, bitmap e function-based)
-- ===========================================================================
-- Voltar aos indices do script 03, para o script poder ser repetido:
-- apagar os indices desta fase e recriar idx_fk_bilhete_voo (apagado em 2.2)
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
                IF SQLCODE != -1418 THEN   -- ORA-01418: o indice nao existe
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
-- 2.1 B-tree: EVENTO_SISTEMA (data_evento)
-- Consulta comum: ultimas 100 operacoes do historico (pagina de relatorios, RR06).
-- Sem indice o Oracle le todos os eventos e ordena-os para ficar com 100.
-- ---------------------------------------------------------------------------
PROMPT >>> 2.1 ANTES do indice B-tree (data_evento)
EXPLAIN PLAN SET STATEMENT_ID = 'I1_ANTES' FOR
SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA
ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I1_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ultimos 100 eventos - sem indice', 'SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY');

CREATE INDEX idx_evento_data ON EVENTO_SISTEMA (data_evento) TABLESPACE ts_algarsky_idx;

PROMPT >>> 2.1 DEPOIS do indice B-tree: le o indice do fim para o inicio e para aos 100
EXPLAIN PLAN SET STATEMENT_ID = 'I1_DEPOIS' FOR
SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA
ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I1_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ultimos 100 eventos - com indice', 'SELECT id_evento, data_evento, tipo_evento FROM EVENTO_SISTEMA ORDER BY data_evento DESC FETCH FIRST 100 ROWS ONLY');

-- ---------------------------------------------------------------------------
-- 2.2 Composto: BILHETE (id_voo, estado)
-- Consulta comum: lugares ocupados de um voo (FN_TAXA_OCUPACAO, SP_EMITIR_BILHETE
-- e a pagina de voos, que a chama para cada voo). Com o indice so de id_voo o
-- Oracle tem de ir a tabela ver o estado de cada bilhete; com (id_voo, estado)
-- responde so com o indice.
-- ---------------------------------------------------------------------------
PROMPT >>> 2.2 ANTES do indice composto (le a tabela BILHETE toda)
EXPLAIN PLAN SET STATEMENT_ID = 'I2_ANTES' FOR
SELECT COUNT(*) FROM BILHETE WHERE id_voo = 100 AND estado <> 'CANCELADO';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I2_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ocupacao dos 3200 voos - sem indice composto', 'SELECT SUM(FN_TAXA_OCUPACAO(id_voo)) AS total FROM VOO', 3);

CREATE INDEX idx_bilhete_voo_estado ON BILHETE (id_voo, estado) TABLESPACE ts_algarsky_idx;

PROMPT >>> 2.2 DEPOIS do indice composto (so o indice, sem ir a tabela)
EXPLAIN PLAN SET STATEMENT_ID = 'I2_DEPOIS' FOR
SELECT COUNT(*) FROM BILHETE WHERE id_voo = 100 AND estado <> 'CANCELADO';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I2_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Ocupacao dos 3200 voos - com indice composto', 'SELECT SUM(FN_TAXA_OCUPACAO(id_voo)) AS total FROM VOO', 3);

-- O indice composto comeca por id_voo, por isso tambem serve a FK de BILHETE
-- para VOO: o indice simples idx_fk_bilhete_voo (script 03) fica repetido.
DROP INDEX idx_fk_bilhete_voo;

-- ---------------------------------------------------------------------------
-- 2.3 Bitmap: EVENTO_SISTEMA_HIST (tipo_evento), LOCAL (um por particao)
-- tipo_evento tem poucos valores diferentes (8) e o historico so recebe dados
-- de uma vez, no expurgo: e o caso ideal para um bitmap. Contagens por tipo
-- sao respondidas so com o indice, sem ler a tabela.
-- (Nao se pos um bitmap em EVENTO_SISTEMA: recebe um INSERT por operacao e um
-- bitmap bloqueia muitas linhas de cada vez em escritas concorrentes.)
-- ---------------------------------------------------------------------------
PROMPT >>> 2.3 ANTES do indice bitmap (le todas as particoes do historico)
EXPLAIN PLAN SET STATEMENT_ID = 'I3_ANTES' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = 'CANCELAR_RESERVA';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I3_ANTES', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Cancelamentos no historico - sem bitmap', 'SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = ''CANCELAR_RESERVA''');

CREATE BITMAP INDEX idx_hist_tipo_evento ON EVENTO_SISTEMA_HIST (tipo_evento) LOCAL TABLESPACE ts_algarsky_idx;

PROMPT >>> 2.3 DEPOIS do indice bitmap (BITMAP INDEX SINGLE VALUE, sem ler a tabela)
EXPLAIN PLAN SET STATEMENT_ID = 'I3_DEPOIS' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = 'CANCELAR_RESERVA';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I3_DEPOIS', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Cancelamentos no historico - com bitmap', 'SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST WHERE tipo_evento = ''CANCELAR_RESERVA''');

-- ---------------------------------------------------------------------------
-- 2.4 Function-based: EVENTO_SISTEMA (TRUNC(data_evento)) - NAO FICA
-- Consulta: eventos de um dia escrita com TRUNC(data_evento) = dia. A funcao
-- sobre a coluna impede o uso do indice B-tree e das particoes (le tudo).
-- O indice sobre TRUNC(data_evento) resolve, mas a mesma consulta escrita como
-- intervalo (>= dia e < dia + 1) ja usa as particoes e o indice idx_evento_data,
-- com o mesmo custo. Manter o indice so acrescentava trabalho a cada INSERT.
-- ---------------------------------------------------------------------------
PROMPT >>> 2.4 ANTES do indice function-based (TRUNC na coluna: le o indice inteiro)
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

PROMPT >>> 2.4 Alternativa sem o indice: a mesma consulta como intervalo de datas
EXPLAIN PLAN SET STATEMENT_ID = 'I4_INTERVALO' FOR
SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE data_evento >= TRUNC(SYSDATE) - 1 AND data_evento < TRUNC(SYSDATE);
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'I4_INTERVALO', 'TYPICAL'));
EXEC SP_MEDIR_CONSULTA('Eventos de ontem (intervalo) - sem indice FB', 'SELECT COUNT(*) FROM EVENTO_SISTEMA WHERE data_evento >= TRUNC(SYSDATE) - 1 AND data_evento < TRUNC(SYSDATE)');

-- Decisao: o indice function-based nao fica (ver o relatorio)
DROP INDEX idx_evento_dia;


-- ===========================================================================
-- 3. HINTS
-- ===========================================================================
-- ---------------------------------------------------------------------------
-- 3.1 FULL: historico de operacoes da pagina de relatorios (RR06), a mesma
-- consulta do frontend, com os filtros opcionais (:email IS NULL OR ...).
-- Sem hint o otimizador usa o indice idx_evento_pesquisa: para cada utilizador
-- le os eventos um a um pela ROWID (centenas de milhares de leituras soltas).
-- O custo estimado e baixo, mas na pratica e lento. Com FULL(e) o Oracle le as
-- particoes de EVENTO_SISTEMA de seguida (leituras de varios blocos de uma vez)
-- e ordena: o custo estimado e maior, mas a consulta e mais rapida.
-- ---------------------------------------------------------------------------
PROMPT >>> 3.1 Sem hint (indice idx_evento_pesquisa + TABLE ACCESS BY GLOBAL INDEX ROWID)
EXPLAIN PLAN SET STATEMENT_ID = 'H1_SEM' FOR
SELECT e.id_evento, e.data_evento, u.email, e.tipo_evento, e.descricao
FROM EVENTO_SISTEMA e JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
WHERE (:email IS NULL OR u.email = LOWER(:email)) AND (:tipo IS NULL OR e.tipo_evento = :tipo)
  AND (:de IS NULL OR e.data_evento >= TO_DATE(:de, 'YYYY-MM-DD'))
  AND (:ate IS NULL OR e.data_evento < TO_DATE(:ate, 'YYYY-MM-DD') + 1)
ORDER BY e.data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H1_SEM', 'BASIC +COST'));

PROMPT >>> 3.1 Com o hint FULL(e) (TABLE ACCESS FULL das particoes)
EXPLAIN PLAN SET STATEMENT_ID = 'H1_COM' FOR
SELECT /*+ FULL(e) */ e.id_evento, e.data_evento, u.email, e.tipo_evento, e.descricao
FROM EVENTO_SISTEMA e JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
WHERE (:email IS NULL OR u.email = LOWER(:email)) AND (:tipo IS NULL OR e.tipo_evento = :tipo)
  AND (:de IS NULL OR e.data_evento >= TO_DATE(:de, 'YYYY-MM-DD'))
  AND (:ate IS NULL OR e.data_evento < TO_DATE(:ate, 'YYYY-MM-DD') + 1)
ORDER BY e.data_evento DESC FETCH FIRST 100 ROWS ONLY;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H1_COM', 'BASIC +COST'));

-- Tempo das duas versoes: sem filtros (quando se abre a pagina) e filtrada por email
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

    -- abre a consulta e le as 100 linhas, como o frontend (5 vezes, depois de aquecer a cache)
    PROCEDURE medir (p_descricao IN VARCHAR2, p_hint IN VARCHAR2, p_filtro_email IN VARCHAR2) IS
    BEGIN
        FOR i IN 0 .. 5 LOOP
            IF i = 1 THEN
                v_inicio := SYSTIMESTAMP;
            END IF;
            -- cada :nome aparece duas vezes na consulta, por isso cada valor e passado duas vezes
            OPEN c FOR REPLACE(v_sql, 'HINT', p_hint)
                USING p_filtro_email, p_filtro_email, v_nulo, v_nulo, v_nulo, v_nulo, v_nulo, v_nulo;
            LOOP
                FETCH c INTO v_id, v_data, v_email, v_tipo, v_desc;
                EXIT WHEN c%NOTFOUND;
            END LOOP;
            CLOSE c;
        END LOOP;
        DBMS_OUTPUT.PUT_LINE(RPAD(p_descricao, 50) || ': '
            || TO_CHAR(EXTRACT(SECOND FROM (SYSTIMESTAMP - v_inicio)) * 1000 / 5, 'FM99990.00') || ' ms por execucao');
    END;
BEGIN
    medir('Historico sem filtros - sem hint',      NULL,             NULL);
    medir('Historico sem filtros - com FULL(e)',   '/*+ FULL(e) */', NULL);
    medir('Historico de um utilizador - sem hint', NULL,             'ana.costa@email.pt');
    medir('Historico de um utilizador - com FULL', '/*+ FULL(e) */', 'ana.costa@email.pt');
END;
/

-- ---------------------------------------------------------------------------
-- 3.2 RESULT_CACHE: relatorios que sao abertos muitas vezes (RR02).
-- O resultado fica guardado na memoria do servidor (result cache). Enquanto
-- BILHETE, VOO, ROTA e AEROPORTO nao mudarem, a consulta seguinte nao volta a
-- juntar e agrupar os 42 000 bilhetes: le o resultado guardado. Quando uma
-- destas tabelas muda, o Oracle invalida o resultado sozinho.
-- ---------------------------------------------------------------------------
PROMPT >>> 3.2 Com o hint RESULT_CACHE (operacao RESULT CACHE no plano)
EXPLAIN PLAN SET STATEMENT_ID = 'H2_COM' FOR
SELECT /*+ RESULT_CACHE */ * FROM V_RANKING_ROTAS;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'H2_COM', 'BASIC'));

BEGIN
    SP_MEDIR_CONSULTA('Ranking de rotas - sem hint', 'SELECT * FROM V_RANKING_ROTAS');
    SP_MEDIR_CONSULTA('Ranking de rotas - com RESULT_CACHE', 'SELECT /*+ RESULT_CACHE */ * FROM V_RANKING_ROTAS');
    SP_MEDIR_CONSULTA('Ocupacao dos voos - sem hint', 'SELECT * FROM V_OCUPACAO_VOOS');
    SP_MEDIR_CONSULTA('Ocupacao dos voos - com RESULT_CACHE', 'SELECT /*+ RESULT_CACHE */ * FROM V_OCUPACAO_VOOS');
END;
/

-- ---------------------------------------------------------------------------
-- 3.3 PARALLEL e APPEND (os hints do expurgo, script 19) - NAO MELHORARAM AQUI
-- PARALLEL: a edicao Oracle Free nao tem execucao paralela ("Parallel
-- execution" = FALSE em V$OPTION). O hint e aceite mas ignorado: o plano nao
-- tem operacoes PX e o tempo e igual. Numa edicao Enterprise o mesmo codigo
-- divide a leitura por varios processos.
-- APPEND: com 655 000 linhas a insercao direta nao foi mais rapida (escreve
-- os blocos diretamente no disco e recolhe estatisticas da tabela vazia). A
-- vantagem e gerar quase nenhum undo, por isso mantem-se no expurgo.
-- ---------------------------------------------------------------------------
PROMPT >>> 3.3 Opcoes da edicao instalada
SELECT parameter, value FROM V$OPTION WHERE parameter IN ('Parallel execution', 'Parallel load');

PROMPT >>> 3.3 Plano com o hint PARALLEL(h 4): sem operacoes PX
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
BEGIN
    v_inicio := SYSTIMESTAMP;
    INSERT INTO TESTE_APPEND SELECT * FROM EVENTO_SISTEMA_HIST;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE(RPAD('Copiar o historico - sem hint', 50) || ': '
        || TO_CHAR(EXTRACT(SECOND FROM (SYSTIMESTAMP - v_inicio)) * 1000, 'FM99990') || ' ms');

    EXECUTE IMMEDIATE 'TRUNCATE TABLE TESTE_APPEND';

    v_inicio := SYSTIMESTAMP;
    INSERT /*+ APPEND */ INTO TESTE_APPEND SELECT * FROM EVENTO_SISTEMA_HIST;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE(RPAD('Copiar o historico - com APPEND', 50) || ': '
        || TO_CHAR(EXTRACT(SECOND FROM (SYSTIMESTAMP - v_inicio)) * 1000, 'FM99990') || ' ms');
END;
/

DROP TABLE TESTE_APPEND PURGE;


-- ===========================================================================
-- Resumo: indices que ficam depois da analise
-- ===========================================================================
PROMPT >>> Indices da Fase 3
SELECT index_name, index_type, table_name, partitioned, tablespace_name
FROM USER_INDEXES
WHERE index_name IN ('IDX_EVENTO_DATA', 'IDX_BILHETE_VOO_ESTADO', 'IDX_HIST_TIPO_EVENTO')
ORDER BY index_name;
