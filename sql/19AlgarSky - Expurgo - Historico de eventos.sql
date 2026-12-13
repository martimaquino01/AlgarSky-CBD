-- 19 - Fase 3: expurgo de historico
-- EVENTO_SISTEMA e a tabela de movimentos que mais cresce (1 000 000 de
-- eventos em 3 anos). Os eventos com mais de p_meses meses passam para a
-- tabela de historico EVENTO_SISTEMA_HIST (script 03) e sao apagados de
-- EVENTO_SISTEMA, que fica pequena e rapida para o dia a dia.
SET SERVEROUTPUT ON SIZE UNLIMITED

-- SP_EXPURGAR_EVENTOS
--  * bulk insert: um so INSERT ... SELECT copia todas as linhas de uma vez, com o
--    hint APPEND (insercao direta: escreve blocos novos no fim da tabela, sem
--    procurar espaco livre e quase sem gerar undo);
--  * paralelismo: com p_paralelismo > 1 o INSERT e o DELETE sao divididos por
--    varios processos (hints ENABLE_PARALLEL_DML e PARALLEL(n));
--  * tudo numa transacao: se o DELETE falhar, o INSERT tambem e desfeito.
-- O grau de paralelismo vem de um parametro, por isso o comando e montado em
-- texto e executado com EXECUTE IMMEDIATE (como na camada 1).
-- Ao contrario dos procedimentos da camada 2, faz COMMIT: e um processo de
-- manutencao corrido sozinho (por exemplo, todas as noites), e depois de uma
-- insercao direta a tabela so pode ser lida depois do COMMIT.
CREATE OR REPLACE PROCEDURE SP_EXPURGAR_EVENTOS (
    p_meses       IN NUMBER,             -- eventos com mais de p_meses meses vao para o historico
    p_paralelismo IN NUMBER DEFAULT 1    -- 1 = sem paralelismo; 2, 4, ... = numero de processos
) IS
    c_origem     CONSTANT VARCHAR2(30) := 'SP_EXPURGAR_EVENTOS';
    v_limite     TIMESTAMP;
    v_hint_ins   VARCHAR2(100);
    v_hint_del   VARCHAR2(100);
    v_inicio     NUMBER;
    v_copiados   NUMBER;
    v_apagados   NUMBER;
BEGIN
    IF p_meses IS NULL OR p_meses < 1 THEN
        SP_ERRO(c_origem, -20010, 'O numero de meses a manter tem de ser pelo menos 1.');
    END IF;
    IF p_paralelismo IS NULL OR p_paralelismo < 1 OR p_paralelismo > 16 THEN
        SP_ERRO(c_origem, -20010, 'O grau de paralelismo tem de estar entre 1 e 16.');
    END IF;

    -- limite no inicio de um mes: o expurgo leva particoes mensais inteiras
    v_limite := ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -p_meses);

    IF p_paralelismo = 1 THEN
        v_hint_ins := 'APPEND';
        v_hint_del := NULL;
    ELSE
        v_hint_ins := 'ENABLE_PARALLEL_DML APPEND PARALLEL(' || p_paralelismo || ')';
        v_hint_del := 'ENABLE_PARALLEL_DML PARALLEL(' || p_paralelismo || ')';
    END IF;

    v_inicio := DBMS_UTILITY.GET_TIME;   -- centesimos de segundo

    -- 1) copiar para o historico (bulk insert)
    EXECUTE IMMEDIATE
        'INSERT /*+ ' || v_hint_ins || ' */ INTO EVENTO_SISTEMA_HIST '
        || '(id_evento, id_utilizador, tipo_evento, data_evento, descricao) '
        || 'SELECT id_evento, id_utilizador, tipo_evento, data_evento, descricao '
        || 'FROM EVENTO_SISTEMA WHERE data_evento < :limite'
        USING v_limite;
    v_copiados := SQL%ROWCOUNT;

    -- 2) apagar da tabela de movimentos
    EXECUTE IMMEDIATE
        'DELETE /*+ ' || v_hint_del || ' */ FROM EVENTO_SISTEMA WHERE data_evento < :limite'
        USING v_limite;
    v_apagados := SQL%ROWCOUNT;

    -- seguranca: so se grava se tudo o que foi apagado ficou no historico
    IF v_copiados <> v_apagados THEN
        ROLLBACK;
        SP_ERRO(c_origem, -20010, 'Expurgo cancelado: copiados ' || v_copiados
                || ' eventos mas apagados ' || v_apagados || '.');
    END IF;
    COMMIT;

    DBMS_OUTPUT.PUT_LINE('Expurgo (paralelismo ' || p_paralelismo || '): ' || v_apagados
        || ' eventos anteriores a ' || TO_CHAR(v_limite, 'YYYY-MM-DD') || ' passaram para o historico em '
        || TO_CHAR((DBMS_UTILITY.GET_TIME - v_inicio) / 100, 'FM9990.00') || ' s');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/


-- TESTE COM E SEM PARALELISMO
-- O mesmo expurgo e feito duas vezes: primeiro sem paralelismo e depois com
-- paralelismo 4. Entre os dois, os eventos voltam do historico para
-- EVENTO_SISTEMA (SP_REPOR_EVENTOS, so para o teste), para os dois expurgos
-- moverem exatamente as mesmas linhas. Os eventos dos ultimos 12 meses ficam.
-- Nota: na edicao Oracle Free (a das aulas) nao ha execucao paralela
-- ("Parallel execution" = FALSE em V$OPTION): o hint PARALLEL e ignorado, o
-- plano nao tem operacoes PX e os dois tempos ficam iguais. Numa edicao
-- Enterprise o mesmo procedimento divide o INSERT e o DELETE por p_paralelismo
-- processos. Ver tambem o script 20 (secao 3.3).

-- Devolve os eventos do historico a EVENTO_SISTEMA (so para repetir o teste)
CREATE OR REPLACE PROCEDURE SP_REPOR_EVENTOS IS
BEGIN
    INSERT INTO EVENTO_SISTEMA (id_evento, id_utilizador, tipo_evento, data_evento, descricao)
    SELECT id_evento, id_utilizador, tipo_evento, data_evento, descricao
    FROM EVENTO_SISTEMA_HIST;
    COMMIT;
    EXECUTE IMMEDIATE 'TRUNCATE TABLE EVENTO_SISTEMA_HIST';
END;
/

PROMPT >>> Eventos antes do expurgo
SELECT (SELECT COUNT(*) FROM EVENTO_SISTEMA)      AS evento_sistema,
       (SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST) AS evento_sistema_hist
FROM DUAL;

PROMPT >>> 1. Expurgo SEM paralelismo
EXEC SP_EXPURGAR_EVENTOS(12, 1);

PROMPT >>> Repor os eventos (para repetir o mesmo expurgo)
EXEC SP_REPOR_EVENTOS;

PROMPT >>> 2. Expurgo COM paralelismo (4 processos)
EXEC SP_EXPURGAR_EVENTOS(12, 4);

PROMPT >>> Eventos depois do expurgo
SELECT (SELECT COUNT(*) FROM EVENTO_SISTEMA)      AS evento_sistema,
       (SELECT COUNT(*) FROM EVENTO_SISTEMA_HIST) AS evento_sistema_hist
FROM DUAL;

PROMPT >>> Historico por ano (uma particao por ano)
SELECT EXTRACT(YEAR FROM data_evento) AS ano, COUNT(*) AS eventos
FROM EVENTO_SISTEMA_HIST
GROUP BY EXTRACT(YEAR FROM data_evento)
ORDER BY ano;

-- Plano de execucao do INSERT com paralelismo. Numa edicao com execucao paralela
-- aparecem operacoes PX (PX COORDINATOR, PX SEND, PX BLOCK ITERATOR), que mostram
-- o trabalho dividido por processos; na edicao Free o plano e o mesmo do expurgo
-- sem paralelismo (LOAD AS SELECT = insercao direta do APPEND).
PROMPT >>> Plano do bulk insert com o hint PARALLEL(4) (na edicao Free nao aparecem operacoes PX)
EXPLAIN PLAN SET STATEMENT_ID = 'EXPURGO_PARALELO' FOR
INSERT /*+ ENABLE_PARALLEL_DML APPEND PARALLEL(4) */ INTO EVENTO_SISTEMA_HIST
    (id_evento, id_utilizador, tipo_evento, data_evento, descricao)
SELECT id_evento, id_utilizador, tipo_evento, data_evento, descricao
FROM EVENTO_SISTEMA
WHERE data_evento < ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -12);

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'EXPURGO_PARALELO', 'BASIC +PARALLEL +PARTITION'));
