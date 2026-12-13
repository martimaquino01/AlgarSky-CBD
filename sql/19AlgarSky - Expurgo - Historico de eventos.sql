-- 19 - Expurgo de historico (Fase 3)
-- Move os eventos antigos de EVENTO_SISTEMA para EVENTO_SISTEMA_HIST usando
-- bulk insert (APPEND) e paralelismo (ALTER SESSION ENABLE PARALLEL DML + PARALLEL).
SET SERVEROUTPUT ON SIZE UNLIMITED

-- Copia os eventos com mais de p_meses meses para o historico e depois apaga-os
-- da tabela principal. Se p_paralelismo > 1, ativa DML paralelo na sessao e usa
-- os hints PARALLEL no INSERT, no SELECT e no DELETE.
CREATE OR REPLACE PROCEDURE SP_EXPURGAR_EVENTOS (
    p_meses       IN NUMBER,             -- eventos mais antigos que p_meses meses vao para o historico
    p_paralelismo IN NUMBER DEFAULT 1    -- 1 = sem paralelismo; 2, 4, ... = grau de paralelismo
) IS
    c_origem    CONSTANT VARCHAR2(30) := 'SP_EXPURGAR_EVENTOS';
    v_limite    TIMESTAMP;
    v_sql_ins   VARCHAR2(1000);
    v_sql_del   VARCHAR2(1000);
    v_inicio    TIMESTAMP;
    v_tempo     INTERVAL DAY TO SECOND;
    v_segundos  NUMBER;
    v_copiados  NUMBER;
    v_apagados  NUMBER;
BEGIN
    IF p_meses IS NULL OR p_meses < 1 THEN
        SP_ERRO(c_origem, -20010, 'O numero de meses a manter tem de ser pelo menos 1.');
    END IF;
    IF p_paralelismo IS NULL OR p_paralelismo < 1 OR p_paralelismo > 16 THEN
        SP_ERRO(c_origem, -20010, 'O grau de paralelismo tem de estar entre 1 e 16.');
    END IF;

    -- Arredonda para o inicio do mes para mover meses inteiros (alinhado com as particoes)
    v_limite := ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -p_meses);

    v_inicio := SYSTIMESTAMP;

    IF p_paralelismo = 1 THEN
        -- Sem paralelismo: SQL estatico direto com bulk insert (APPEND)
        INSERT /*+ APPEND */ INTO EVENTO_SISTEMA_HIST
            (id_evento, id_utilizador, tipo_evento, data_evento, descricao)
        SELECT id_evento, id_utilizador, tipo_evento, data_evento, descricao
        FROM EVENTO_SISTEMA
        WHERE data_evento < v_limite;
        v_copiados := SQL%ROWCOUNT;

        DELETE FROM EVENTO_SISTEMA
        WHERE data_evento < v_limite;
        v_apagados := SQL%ROWCOUNT;
    ELSE
        -- Com paralelismo: ativa DML paralelo na sessao (como nos slides) e aplica
        -- o grau de paralelismo nos hints (aqui usamos EXECUTE IMMEDIATE so para
        -- colocar o numero p_paralelismo no texto do hint)
        EXECUTE IMMEDIATE 'ALTER SESSION ENABLE PARALLEL DML';

        v_sql_ins := 'INSERT /*+ APPEND PARALLEL(h, ' || p_paralelismo || ') */ INTO EVENTO_SISTEMA_HIST h '
                  || '(id_evento, id_utilizador, tipo_evento, data_evento, descricao) '
                  || 'SELECT /*+ PARALLEL(e, ' || p_paralelismo || ') */ '
                  || 'id_evento, id_utilizador, tipo_evento, data_evento, descricao '
                  || 'FROM EVENTO_SISTEMA e WHERE e.data_evento < :limite';
        v_sql_del := 'DELETE /*+ PARALLEL(e, ' || p_paralelismo || ') */ FROM EVENTO_SISTEMA e '
                  || 'WHERE e.data_evento < :limite';

        EXECUTE IMMEDIATE v_sql_ins USING v_limite;
        v_copiados := SQL%ROWCOUNT;

        EXECUTE IMMEDIATE v_sql_del USING v_limite;
        v_apagados := SQL%ROWCOUNT;
    END IF;

    -- So faz COMMIT se copiou e apagou exatamente o mesmo numero de linhas
    IF v_copiados <> v_apagados THEN
        ROLLBACK;
        SP_ERRO(c_origem, -20010, 'Expurgo cancelado: copiados ' || v_copiados
                || ' eventos mas apagados ' || v_apagados || '.');
    END IF;
    COMMIT;

    v_tempo    := SYSTIMESTAMP - v_inicio;
    v_segundos := EXTRACT(MINUTE FROM v_tempo) * 60 + EXTRACT(SECOND FROM v_tempo);

    DBMS_OUTPUT.PUT_LINE('Expurgo (paralelismo ' || p_paralelismo || '): ' || v_apagados
        || ' eventos anteriores a ' || TO_CHAR(v_limite, 'YYYY-MM-DD') || ' movidos em '
        || TO_CHAR(v_segundos, 'FM9990.00') || ' s');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/


-- ===========================================================================
-- TESTE DE COMPARACAO: SEM PARALELISMO (1) VS COM PARALELISMO (4)
-- Correr apenas em ambiente de demonstracao/testes (nao deixar correr em
-- producao, pois o bloco intermedio repoe os eventos para repetir o teste).
-- Nota: no Oracle Free a execucao paralela vem desativada (V$OPTION), por isso
-- o hint PARALLEL e ignorado e os tempos ficam parecidos.
-- ===========================================================================

PROMPT >>> Eventos antes do expurgo
SELECT (SELECT COUNT(*) FROM EVENTO_SISTEMA)      AS evento_sistema,
       (SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST) AS evento_sistema_hist
FROM DUAL;

PROMPT >>> 1. Expurgo SEM paralelismo
EXEC SP_EXPURGAR_EVENTOS(12, 1);

-- Bloco anonimo (so para este teste, sem criar procedure permanente com TRUNCATE):
-- devolve os eventos movidos para EVENTO_SISTEMA para testar o grau 4 com os mesmos dados
PROMPT >>> Repor eventos (apenas para repetir o teste com os mesmos dados)
BEGIN
    INSERT INTO EVENTO_SISTEMA (id_evento, id_utilizador, tipo_evento, data_evento, descricao)
    SELECT id_evento, id_utilizador, tipo_evento, data_evento, descricao
    FROM EVENTO_SISTEMA_HIST;
    COMMIT;
    EXECUTE IMMEDIATE 'TRUNCATE TABLE EVENTO_SISTEMA_HIST';
END;
/

PROMPT >>> 2. Expurgo COM paralelismo (grau 4)
EXEC SP_EXPURGAR_EVENTOS(12, 4);

PROMPT >>> Eventos depois do expurgo
SELECT (SELECT COUNT(*) FROM EVENTO_SISTEMA)      AS evento_sistema,
       (SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST) AS evento_sistema_hist
FROM DUAL;

PROMPT >>> Distribuicao do historico por ano (particoes RANGE anuais)
SELECT EXTRACT(YEAR FROM data_evento) AS ano, COUNT(*) AS eventos
FROM EVENTO_SISTEMA_HIST
GROUP BY EXTRACT(YEAR FROM data_evento)
ORDER BY ano;

-- Mostra o plano do INSERT paralelo: numa edicao Enterprise aparecem operacoes PX;
-- no Oracle Free aparece apenas LOAD AS SELECT (bulk insert do APPEND).
PROMPT >>> Plano de execucao do bulk insert com PARALLEL(4)
ALTER SESSION ENABLE PARALLEL DML;
EXPLAIN PLAN SET STATEMENT_ID = 'EXPURGO_PARALELO' FOR
INSERT /*+ APPEND PARALLEL(h, 4) */ INTO EVENTO_SISTEMA_HIST h
    (id_evento, id_utilizador, tipo_evento, data_evento, descricao)
SELECT /*+ PARALLEL(e, 4) */ id_evento, id_utilizador, tipo_evento, data_evento, descricao
FROM EVENTO_SISTEMA e
WHERE e.data_evento < ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -12);

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'EXPURGO_PARALELO', 'BASIC +PARALLEL +PARTITION'));
