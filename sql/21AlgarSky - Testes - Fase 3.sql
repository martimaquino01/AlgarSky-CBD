-- 21 - Testes da Fase 3 (reporting, expurgo e auditoria)
-- Cada teste imprime [OK] quando passa. No fim fazemos ROLLBACK para nao deixar
-- dados de teste misturados na base de dados.
SET SERVEROUTPUT ON SIZE UNLIMITED

PROMPT >>> D. TESTES DO REPORTING (views e materialized view)

DECLARE
    v_total   NUMBER;
    v_alertas NUMBER;
    v_texto   VARCHAR2(200);
BEGIN
    -- D01: a view de ocupacao tem de dar o mesmo que a funcao FN_TAXA_OCUPACAO
    BEGIN
        SELECT COUNT(*) INTO v_total
        FROM V_OCUPACAO_VOOS
        WHERE ocupacao_pct <> FN_TAXA_OCUPACAO(id_voo);
        IF v_total = 0 THEN
            DBMS_OUTPUT.PUT_LINE('D01 [OK]    V_OCUPACAO_VOOS igual a FN_TAXA_OCUPACAO em todos os voos');
        ELSE
            DBMS_OUTPUT.PUT_LINE('D01 [FALHA] ' || v_total || ' voos com ocupacao diferente');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D01 [FALHA] ' || SQLERRM);
    END;

    -- D02: alerta de ocupacao elevada so aparece a partir de 90% (RR05)
    BEGIN
        SELECT COUNT(*) INTO v_total
        FROM V_OCUPACAO_VOOS
        WHERE (alerta <> 'OK' AND ocupacao_pct < 90) OR (alerta = 'OK' AND ocupacao_pct >= 90);
        SELECT COUNT(*) INTO v_alertas FROM V_OCUPACAO_VOOS WHERE alerta <> 'OK';
        IF v_total = 0 THEN
            DBMS_OUTPUT.PUT_LINE('D02 [OK]    Alerta de ocupacao elevada correto (' || v_alertas || ' voos com alerta)');
        ELSE
            DBMS_OUTPUT.PUT_LINE('D02 [FALHA] ' || v_total || ' voos com alerta errado');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D02 [FALHA] ' || SQLERRM);
    END;

    -- D03: a rota em 1.o lugar no RANK tem de ser a que tem mais bilhetes (RR02)
    BEGIN
        SELECT MAX(rota) INTO v_texto FROM V_RANKING_ROTAS
        WHERE ranking_bilhetes = 1
          AND bilhetes = (SELECT MAX(bilhetes) FROM V_RANKING_ROTAS);
        IF v_texto IS NOT NULL THEN
            DBMS_OUTPUT.PUT_LINE('D03 [OK]    Rota mais procurada (RANK = 1): ' || v_texto);
        ELSE
            DBMS_OUTPUT.PUT_LINE('D03 [FALHA] a rota com mais bilhetes nao tem RANK = 1');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D03 [FALHA] ' || SQLERRM);
    END;

    -- D04: o ranking de destinos recomeca em cada aeroporto de origem (todas as origens tem posicao = 1)
    BEGIN
        SELECT COUNT(DISTINCT origem) INTO v_total FROM V_RANKING_DESTINOS WHERE posicao = 1;
        SELECT COUNT(DISTINCT origem) INTO v_alertas FROM V_RANKING_DESTINOS;
        IF v_total > 0 AND v_total = v_alertas THEN
            DBMS_OUTPUT.PUT_LINE('D04 [OK]    ' || v_total || ' aeroportos de origem, todos com destino n.o 1');
        ELSE
            DBMS_OUTPUT.PUT_LINE('D04 [FALHA] origens com posicao 1 (' || v_total || ') <> total de origens (' || v_alertas || ')');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D04 [FALHA] ' || SQLERRM);
    END;

    -- D05: a materialized view bate certo com os pagamentos concluidos por mes (RR03)
    BEGIN
        SELECT COUNT(*) INTO v_total
        FROM MV_RECEITAS_MENSAIS m
        WHERE m.receita <> (SELECT NVL(SUM(valor), 0) FROM PAGAMENTO
                            WHERE estado = 'CONCLUIDO' AND TO_CHAR(data_pagamento, 'YYYY-MM') = m.mes);
        IF v_total = 0 THEN
            DBMS_OUTPUT.PUT_LINE('D05 [OK]    MV_RECEITAS_MENSAIS igual aos pagamentos concluidos de cada mes');
        ELSE
            DBMS_OUTPUT.PUT_LINE('D05 [FALHA] ' || v_total || ' meses com receita diferente');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D05 [FALHA] ' || SQLERRM);
    END;

    -- D06: taxa de cancelamento por mes (RR04) - confirma ranking = 1 e taxas entre 0% e 100%
    BEGIN
        SELECT COUNT(*) INTO v_total
        FROM V_CANCELAMENTOS_MENSAIS
        WHERE taxa_cancelamento_pct < 0 OR taxa_cancelamento_pct > 100;

        SELECT MAX(mes) || ' (' || MAX(taxa_cancelamento_pct) || '%)' INTO v_texto
        FROM V_CANCELAMENTOS_MENSAIS
        WHERE ranking = 1
          AND canceladas = (SELECT MAX(canceladas) FROM V_CANCELAMENTOS_MENSAIS);

        IF v_total = 0 AND v_texto IS NOT NULL THEN
            DBMS_OUTPUT.PUT_LINE('D06 [OK]    Mes com mais cancelamentos (ranking = 1): ' || v_texto);
        ELSE
            DBMS_OUTPUT.PUT_LINE('D06 [FALHA] ranking ou taxa de cancelamento inconsistente');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D06 [FALHA] ' || SQLERRM);
    END;

    -- D07: regra de risco - quebra de 30% ou mais (e nunca alerta se o periodo anterior tinha 0)
    BEGIN
        SELECT COUNT(*) INTO v_total
        FROM V_ALERTA_QUEBRA_PROCURA
        WHERE (alerta <> 'OK' AND (bilhetes_30_dias_anteriores = 0
                                   OR bilhetes_ultimos_30_dias > bilhetes_30_dias_anteriores * 0.7))
           OR (alerta = 'OK'  AND bilhetes_30_dias_anteriores > 0
                                   AND bilhetes_ultimos_30_dias <= bilhetes_30_dias_anteriores * 0.7);
        SELECT COUNT(*) INTO v_alertas FROM V_ALERTA_QUEBRA_PROCURA WHERE alerta <> 'OK';
        IF v_total = 0 THEN
            DBMS_OUTPUT.PUT_LINE('D07 [OK]    Alerta de quebra na procura correto (' || v_alertas || ' rotas com alerta)');
        ELSE
            DBMS_OUTPUT.PUT_LINE('D07 [FALHA] ' || v_total || ' rotas com alerta errado');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D07 [FALHA] ' || SQLERRM);
    END;
END;
/

-- D08: refresh manual da materialized view (REFRESH COMPLETE ON DEMAND) e verificacao de estado
DECLARE
    v_data      DATE;
    v_staleness VARCHAR2(30);
BEGIN
    DBMS_MVIEW.REFRESH('MV_RECEITAS_MENSAIS', 'C');
    SELECT last_refresh_date, staleness INTO v_data, v_staleness
    FROM USER_MVIEWS
    WHERE mview_name = 'MV_RECEITAS_MENSAIS';

    IF v_data IS NOT NULL AND v_staleness = 'FRESH' THEN
        DBMS_OUTPUT.PUT_LINE('D08 [OK]    MV atualizada em ' || TO_CHAR(v_data, 'YYYY-MM-DD HH24:MI:SS') || ' (FRESH)');
    ELSE
        DBMS_OUTPUT.PUT_LINE('D08 [FALHA] estado inesperado apos refresh: ' || v_staleness);
    END IF;
EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('D08 [FALHA] ' || SQLERRM);
END;
/


PROMPT >>> E. TESTES DO EXPURGO DE HISTORICO

DECLARE
    v_limite      TIMESTAMP := ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -12);
    v_total       NUMBER;
    v_ativos      NUMBER;
    v_hist        NUMBER;
    v_hist_depois NUMBER;
BEGIN
    -- E01: numero de meses invalido
    BEGIN
        SP_EXPURGAR_EVENTOS(0, 1);
        DBMS_OUTPUT.PUT_LINE('E01 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('E01 [OK]    Meses invalidos -> ' || SQLERRM);
    END;

    -- E02: grau de paralelismo invalido
    BEGIN
        SP_EXPURGAR_EVENTOS(12, 0);
        DBMS_OUTPUT.PUT_LINE('E02 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('E02 [OK]    Paralelismo invalido -> ' || SQLERRM);
    END;

    -- E03: apos o script 19, nao sobram eventos antigos em EVENTO_SISTEMA
    SELECT COUNT(*) INTO v_total FROM EVENTO_SISTEMA WHERE data_evento < v_limite;
    IF v_total = 0 THEN
        DBMS_OUTPUT.PUT_LINE('E03 [OK]    Nenhum evento anterior a ' || TO_CHAR(v_limite, 'YYYY-MM-DD') || ' em EVENTO_SISTEMA');
    ELSE
        DBMS_OUTPUT.PUT_LINE('E03 [FALHA] ainda ha ' || v_total || ' eventos antigos');
    END IF;

    -- E04: o historico recebeu registos e so contem eventos anteriores a data limite
    SELECT COUNT(*) INTO v_ativos FROM EVENTO_SISTEMA;
    SELECT COUNT(*) INTO v_hist FROM EVENTO_SISTEMA_HIST;
    SELECT COUNT(*) INTO v_total FROM EVENTO_SISTEMA_HIST WHERE data_evento >= v_limite;
    IF v_hist > 0 AND v_total = 0 AND (v_ativos + v_hist) >= 1000000 THEN
        DBMS_OUTPUT.PUT_LINE('E04 [OK]    Historico valido: ' || v_hist || ' eventos antigos, '
                             || v_ativos || ' ativos (total ' || (v_ativos + v_hist) || ', sem perdas)');
    ELSE
        DBMS_OUTPUT.PUT_LINE('E04 [FALHA] historico=' || v_hist || ', recentes no historico=' || v_total
                             || ', total=' || (v_ativos + v_hist));
    END IF;

    -- E05: nenhum evento pode ficar duplicado entre a tabela principal e o historico
    SELECT COUNT(*) INTO v_total
    FROM EVENTO_SISTEMA e JOIN EVENTO_SISTEMA_HIST h ON h.id_evento = e.id_evento;
    IF v_total = 0 THEN
        DBMS_OUTPUT.PUT_LINE('E05 [OK]    Nenhum evento repetido entre EVENTO_SISTEMA e o historico');
    ELSE
        DBMS_OUTPUT.PUT_LINE('E05 [FALHA] ' || v_total || ' eventos repetidos');
    END IF;

    -- E06: repetir o expurgo quando ja nao ha dados antigos nao altera o total do historico
    BEGIN
        SP_EXPURGAR_EVENTOS(12, 1);
        SELECT COUNT(*) INTO v_hist_depois FROM EVENTO_SISTEMA_HIST;
        IF v_hist_depois = v_hist THEN
            DBMS_OUTPUT.PUT_LINE('E06 [OK]    Expurgo repetido sem mover registos (historico manteve ' || v_hist_depois || ')');
        ELSE
            DBMS_OUTPUT.PUT_LINE('E06 [FALHA] historico mudou de ' || v_hist || ' para ' || v_hist_depois);
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('E06 [FALHA] ' || SQLERRM);
    END;
END;
/


PROMPT >>> F. TESTES DA AUDITORIA (operacoes feitas pela camada 2)

DECLARE
    c_operador     CONSTANT NUMBER := 2;
    v_id_inicio    NUMBER;
    v_id_antes     NUMBER;
    v_id_pass      NUMBER;
    v_id_pass2     NUMBER;
    v_id_voo       NUMBER;
    v_id_reserva   NUMBER;
    v_id_bilhete   NUMBER;
    v_id_pagamento NUMBER;
    v_total        NUMBER;
    v_antiga       VARCHAR2(4000);
    v_nova         VARCHAR2(4000);
    v_app          VARCHAR2(64);
    v_partida      DATE := TRUNC(SYSDATE) + 5 + 15 / 24;   -- daqui a 5 dias, as 15:00
BEGIN
    SELECT NVL(MAX(id_auditoria), 0) INTO v_id_inicio FROM AUDITORIA;

    -- F01: INSERT - registar passageiro grava a linha nova, linha antiga NULL e o utilizador da aplicacao
    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_operador, 'Teste Auditoria', 'teste.auditoria@email.pt', 'CC77770001',
                               DATE '1990-05-20', v_id_pass);
        SELECT linha_antiga, linha_nova, utilizador_app INTO v_antiga, v_nova, v_app
        FROM AUDITORIA
        WHERE tabela = 'PASSAGEIRO' AND operacao = 'INSERT' AND id_registo = v_id_pass;
        IF v_antiga IS NULL AND v_nova LIKE '%teste.auditoria@email.pt%' AND v_app = TO_CHAR(c_operador) THEN
            DBMS_OUTPUT.PUT_LINE('F01 [OK]    INSERT auditado (utilizador ' || v_app || '): ' || v_nova);
        ELSE
            DBMS_OUTPUT.PUT_LINE('F01 [FALHA] dados de auditoria inesperados (app=' || v_app || ')');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('F01 [FALHA] ' || SQLERRM);
    END;

    -- F02: INSERT em VOO, RESERVA e BILHETE
    BEGIN
        SP_AGENDAR_VOO(c_operador, 1, 'CS-TNJ', v_partida, v_partida + 1 / 24, v_id_voo);
        SP_CRIAR_RESERVA(c_operador, v_id_pass, v_id_reserva);
        SP_EMITIR_BILHETE(c_operador, v_id_reserva, v_id_voo, '3C', 70, v_id_bilhete);
        SELECT COUNT(*) INTO v_total FROM AUDITORIA
        WHERE id_auditoria > v_id_inicio AND operacao = 'INSERT'
          AND ((tabela = 'VOO' AND id_registo = v_id_voo)
            OR (tabela = 'RESERVA' AND id_registo = v_id_reserva)
            OR (tabela = 'BILHETE' AND id_registo = v_id_bilhete));
        IF v_total = 3 THEN
            DBMS_OUTPUT.PUT_LINE('F02 [OK]    INSERT de VOO, RESERVA e BILHETE auditados');
        ELSE
            DBMS_OUTPUT.PUT_LINE('F02 [FALHA] ' || v_total || ' de 3 registos de auditoria');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('F02 [FALHA] ' || SQLERRM);
    END;

    -- F03: UPDATE - pagamento total passa a reserva de PENDENTE para CONFIRMADA
    BEGIN
        SP_REGISTAR_PAGAMENTO(c_operador, v_id_reserva, 70, 'MBWAY', v_id_pagamento);
        SELECT linha_antiga, linha_nova INTO v_antiga, v_nova
        FROM AUDITORIA
        WHERE tabela = 'RESERVA' AND operacao = 'UPDATE' AND id_registo = v_id_reserva;
        IF v_antiga LIKE '%estado=PENDENTE%' AND v_nova LIKE '%estado=CONFIRMADA%' THEN
            DBMS_OUTPUT.PUT_LINE('F03 [OK]    UPDATE auditado (PENDENTE -> CONFIRMADA):');
            DBMS_OUTPUT.PUT_LINE('            antiga: ' || v_antiga);
            DBMS_OUTPUT.PUT_LINE('            nova:   ' || v_nova);
        ELSE
            DBMS_OUTPUT.PUT_LINE('F03 [FALHA] estados inesperados na auditoria do UPDATE');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('F03 [FALHA] ' || SQLERRM);
    END;

    -- F04: cancelar a reserva altera bilhete, pagamento e reserva (3 UPDATEs)
    BEGIN
        SELECT MAX(id_auditoria) INTO v_id_antes FROM AUDITORIA;
        SP_CANCELAR_RESERVA(c_operador, v_id_reserva);
        SELECT COUNT(*) INTO v_total FROM AUDITORIA
        WHERE id_auditoria > v_id_antes AND operacao = 'UPDATE';
        IF v_total = 3 THEN
            DBMS_OUTPUT.PUT_LINE('F04 [OK]    Cancelamento auditado: 3 UPDATE (bilhete, pagamento e reserva)');
        ELSE
            DBMS_OUTPUT.PUT_LINE('F04 [FALHA] ' || v_total || ' UPDATE auditados (esperados 3)');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('F04 [FALHA] ' || SQLERRM);
    END;

    -- F05: DELETE - apagar um passageiro pela camada 1 guarda so a linha antiga
    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_operador, 'Teste Apagar', 'teste.apagar@email.pt', 'CC77770002',
                               DATE '1985-01-10', v_id_pass2);
        SP_TABELA_REMOVER('PASSAGEIRO', T_LISTA('id_passageiro'), T_LISTA(TO_CHAR(v_id_pass2)));
        SELECT linha_antiga, linha_nova INTO v_antiga, v_nova
        FROM AUDITORIA
        WHERE tabela = 'PASSAGEIRO' AND operacao = 'DELETE' AND id_registo = v_id_pass2;
        IF v_nova IS NULL THEN
            DBMS_OUTPUT.PUT_LINE('F05 [OK]    DELETE auditado (so linha antiga): ' || v_antiga);
        ELSE
            DBMS_OUTPUT.PUT_LINE('F05 [FALHA] o DELETE nao devia ter linha nova');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('F05 [FALHA] ' || SQLERRM);
    END;

    -- F06: se uma operacao for desfeita com ROLLBACK, a auditoria tambem e desfeita
    BEGIN
        SELECT COUNT(*) INTO v_total FROM AUDITORIA;
        SAVEPOINT antes_f06;
        SP_TABELA_ATUALIZAR('VOO', T_LISTA('id_voo', 'estado'), T_LISTA(TO_CHAR(v_id_voo), 'ATRASADO'));
        ROLLBACK TO antes_f06;
        SELECT COUNT(*) - v_total INTO v_total FROM AUDITORIA;
        IF v_total = 0 THEN
            DBMS_OUTPUT.PUT_LINE('F06 [OK]    Operacao desfeita (ROLLBACK) nao ficou na auditoria');
        ELSE
            DBMS_OUTPUT.PUT_LINE('F06 [FALHA] ' || v_total || ' registos de uma operacao desfeita');
        END IF;
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('F06 [FALHA] ' || SQLERRM);
    END;
END;
/

PROMPT >>> F07. Ultimos registos de auditoria criados pelos testes
SELECT id_auditoria, tabela, operacao, id_registo, utilizador_bd, utilizador_app,
       TO_CHAR(data_operacao, 'HH24:MI:SS') AS hora,
       SUBSTR(linha_antiga, 1, 60) AS linha_antiga,
       SUBSTR(linha_nova, 1, 60)   AS linha_nova
FROM AUDITORIA
ORDER BY id_auditoria DESC
FETCH FIRST 20 ROWS ONLY;

-- Desfaz os dados de teste (a auditoria criada acima tambem desaparece)
ROLLBACK;
