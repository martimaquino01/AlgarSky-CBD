-- 14 - Carregamento de dados (2/2): geradores de dados aleatorios
SET SERVEROUTPUT ON

-- PARTE 3 - PROCEDIMENTOS QUE GERAM DADOS ALEATÓRIOS
-- Dados de movimento (voos, reservas, bilhetes, pagamentos e eventos):
-- muitos registos, que seria impraticável escrever à mão.
PROMPT >>> PARTE 3. Procedimentos de geracao de dados aleatorios

-- SP_GERAR_VOOS: p_voos_por_dia voos por dia durante p_numero_dias dias.
CREATE OR REPLACE PROCEDURE SP_GERAR_VOOS (
    p_data_inicio  IN DATE,
    p_numero_dias  IN NUMBER,
    p_voos_por_dia IN NUMBER
) IS
    v_id_rota      NUMBER;
    v_distancia    NUMBER;
    v_id_aviao     NUMBER;
    v_partida      DATE;
    v_chegada      DATE;
    v_atraso       NUMBER;
    v_estado       VARCHAR2(20);
    v_partida_real DATE;
    v_chegada_real DATE;
    v_avioes       NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_avioes FROM AVIAO WHERE estado = 'ATIVO';
    IF p_voos_por_dia > v_avioes THEN
        RAISE_APPLICATION_ERROR(-20010, 'So existem ' || v_avioes || ' avioes ativos.');
    END IF;

    FOR d IN 0 .. p_numero_dias - 1 LOOP
        FOR k IN 1 .. p_voos_por_dia LOOP
            -- rota aleatória
            SELECT id_rota, distancia_km INTO v_id_rota, v_distancia
            FROM ROTA
            ORDER BY DBMS_RANDOM.VALUE
            FETCH FIRST 1 ROW ONLY;

            SELECT id_aviao INTO v_id_aviao
            FROM AVIAO
            WHERE estado = 'ATIVO'
            ORDER BY id_aviao
            OFFSET k - 1 ROWS FETCH NEXT 1 ROW ONLY;

            -- partida entre as 06:00 e as 20:55 (de 5 em 5 minutos)
            -- duração = distância / 750 km/h + 30 minutos
            v_partida := TRUNC(p_data_inicio) + d + 6 / 24 + TRUNC(DBMS_RANDOM.VALUE(0, 180)) * 5 / 1440;
            v_chegada := v_partida + ROUND((v_distancia / 750 + 0.5) * 60) / 1440;

            v_partida_real := NULL;
            v_chegada_real := NULL;
            IF v_chegada < SYSDATE THEN
                IF DBMS_RANDOM.VALUE < 0.04 THEN
                    v_estado := 'CANCELADO';
                ELSE
                    v_estado       := 'CONCLUIDO';
                    v_atraso       := TRUNC(DBMS_RANDOM.VALUE(0, 31)) / 1440; -- 0 a 30 minutos
                    v_partida_real := v_partida + v_atraso;
                    v_chegada_real := v_chegada + v_atraso;
                END IF;
            ELSIF v_partida < SYSDATE THEN
                v_estado       := 'EM_CURSO';
                v_partida_real := v_partida;
            ELSE
                v_estado := 'AGENDADO';
            END IF;

            INSERT INTO VOO (id_rota, id_aviao, data_partida_prevista, data_chegada_prevista,
                             data_partida_real, data_chegada_real, estado)
            VALUES (v_id_rota, v_id_aviao, v_partida, v_chegada, v_partida_real, v_chegada_real, v_estado);
        END LOOP;
    END LOOP;
    COMMIT;
END;
/

-- SP_GERAR_RESERVAS: p_quantidade tentativas de reserva, cada uma com um
-- bilhete e (se não estiver pendente) um pagamento.
--  * metade das reservas vai para os voos "populares" (id múltiplo de 20),
--    para haver voos quase cheios (RR05);
--  * os lugares são atribuídos por ordem: 1A, 1B, ..., 1F, 2A, ...
--  * não ultrapassa a capacidade do avião e não repete o passageiro no voo;
--  * estados coerentes: voo já realizado -> bilhete UTILIZADO; 8% das
--    reservas são canceladas (bilhete CANCELADO e pagamento REEMBOLSADO);
--    nos voos futuros 10% ficam PENDENTE (sem pagamento).
CREATE OR REPLACE PROCEDURE SP_GERAR_RESERVAS (p_quantidade IN NUMBER) IS
    v_id_passageiro NUMBER;
    v_id_voo        NUMBER;
    v_estado_voo    VARCHAR2(20);
    v_partida       DATE;
    v_distancia     NUMBER;
    v_capacidade    NUMBER;
    v_ocupados      NUMBER;
    v_repetido      NUMBER;
    v_id_reserva    NUMBER;
    v_data_reserva  DATE;
    v_estado_res    VARCHAR2(20);
    v_estado_bil    VARCHAR2(20);
    v_lugar         VARCHAR2(5);
    v_preco         NUMBER(10,2);
    v_sorte         NUMBER;
BEGIN
    FOR i IN 1 .. p_quantidade LOOP
        -- passageiro aleatório
        SELECT id_passageiro INTO v_id_passageiro
        FROM PASSAGEIRO
        ORDER BY DBMS_RANDOM.VALUE
        FETCH FIRST 1 ROW ONLY;

        -- voo aleatório (não cancelado)
        IF DBMS_RANDOM.VALUE < 0.5 THEN
            SELECT id_voo INTO v_id_voo
            FROM VOO
            WHERE estado <> 'CANCELADO' AND MOD(id_voo, 20) = 0
            ORDER BY DBMS_RANDOM.VALUE
            FETCH FIRST 1 ROW ONLY;
        ELSE
            SELECT id_voo INTO v_id_voo
            FROM VOO
            WHERE estado <> 'CANCELADO'
            ORDER BY DBMS_RANDOM.VALUE
            FETCH FIRST 1 ROW ONLY;
        END IF;

        SELECT v.estado, v.data_partida_prevista, r.distancia_km, t.capacidade_maxima
        INTO v_estado_voo, v_partida, v_distancia, v_capacidade
        FROM VOO v
        JOIN ROTA r       ON r.id_rota = v.id_rota
        JOIN AVIAO a      ON a.id_aviao = v.id_aviao
        JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
        WHERE v.id_voo = v_id_voo;

        -- todos os bilhetes do voo: cada novo bilhete recebe um lugar novo
        SELECT COUNT(*) INTO v_ocupados FROM BILHETE WHERE id_voo = v_id_voo;

        SELECT COUNT(*) INTO v_repetido
        FROM BILHETE b
        JOIN RESERVA r ON r.id_reserva = b.id_reserva
        WHERE b.id_voo = v_id_voo AND r.id_passageiro = v_id_passageiro;

        IF v_ocupados < v_capacidade AND v_repetido = 0 THEN
            v_lugar        := TO_CHAR(TRUNC(v_ocupados / 6) + 1) || SUBSTR('ABCDEF', MOD(v_ocupados, 6) + 1, 1);
            v_preco        := ROUND(30 + v_distancia * 0.10 + DBMS_RANDOM.VALUE(0, 60), 2);
            v_data_reserva := LEAST(SYSDATE, v_partida - DBMS_RANDOM.VALUE(1, 60));

            v_sorte := DBMS_RANDOM.VALUE;
            IF v_sorte < 0.08 THEN
                v_estado_res := 'CANCELADA';
                v_estado_bil := 'CANCELADO';
            ELSIF v_estado_voo IN ('CONCLUIDO', 'EM_CURSO') THEN
                v_estado_res := 'CONFIRMADA';
                v_estado_bil := 'UTILIZADO';
            ELSIF v_sorte < 0.18 THEN
                v_estado_res := 'PENDENTE';
                v_estado_bil := 'VALIDO';
            ELSE
                v_estado_res := 'CONFIRMADA';
                v_estado_bil := 'VALIDO';
            END IF;

            INSERT INTO RESERVA (id_passageiro, data_reserva, estado)
            VALUES (v_id_passageiro, v_data_reserva, v_estado_res)
            RETURNING id_reserva INTO v_id_reserva;

            INSERT INTO BILHETE (id_reserva, id_voo, lugar, preco, estado)
            VALUES (v_id_reserva, v_id_voo, v_lugar, v_preco, v_estado_bil);

            IF v_estado_res <> 'PENDENTE' THEN
                INSERT INTO PAGAMENTO (id_reserva, data_pagamento, valor, metodo, estado)
                VALUES (v_id_reserva,
                        LEAST(SYSDATE, v_data_reserva + DBMS_RANDOM.VALUE(0, 1)),
                        v_preco,
                        CASE TRUNC(DBMS_RANDOM.VALUE(1, 6))
                            WHEN 1 THEN 'CARTAO_CREDITO'
                            WHEN 2 THEN 'MBWAY'
                            WHEN 3 THEN 'TRANSFERENCIA'
                            WHEN 4 THEN 'PAYPAL'
                            ELSE 'MULTIBANCO'
                        END,
                        CASE WHEN v_estado_res = 'CANCELADA' THEN 'REEMBOLSADO' ELSE 'CONCLUIDO' END);
            END IF;
        END IF;
    END LOOP;
    COMMIT;
END;
/

-- SP_GERAR_EVENTOS: p_quantidade eventos de sistema nos últimos p_dias dias, com tipo de
-- operação e data aleatórios, distribuídos por igual pelos utilizadores.
-- Um único INSERT ... SELECT em vez de um ciclo com p_quantidade INSERTs
-- (bulk insert: o Oracle faz tudo num só comando):
--  * CONNECT BY level <= n gera n linhas a partir da DUAL;
--  * o CROSS JOIN com UTILIZADOR repete essas n linhas para cada utilizador.
-- Nota: o hint /*+ APPEND */ não ajudava aqui, porque o Oracle ignora-o em
-- tabelas com FOREIGN KEY (EVENTO_SISTEMA tem fk_evento_utilizador).
CREATE OR REPLACE PROCEDURE SP_GERAR_EVENTOS (
    p_quantidade IN NUMBER,
    p_dias       IN NUMBER DEFAULT 365   -- Fase 3: periodo (em dias) das datas geradas
) IS
    v_utilizadores NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_utilizadores FROM UTILIZADOR;

    INSERT INTO EVENTO_SISTEMA (id_utilizador, tipo_evento, data_evento, descricao)
    SELECT u.id_utilizador,
           CASE TRUNC(DBMS_RANDOM.VALUE(1, 9))
               WHEN 1 THEN 'LOGIN'
               WHEN 2 THEN 'CONSULTAR_VOOS'
               WHEN 3 THEN 'CRIAR_RESERVA'
               WHEN 4 THEN 'EMITIR_BILHETE'
               WHEN 5 THEN 'REGISTAR_PAGAMENTO'
               WHEN 6 THEN 'CANCELAR_RESERVA'
               WHEN 7 THEN 'AGENDAR_VOO'
               ELSE 'ALTERAR_ESTADO_VOO'
           END,
           SYSDATE - DBMS_RANDOM.VALUE(0, p_dias),
           'Evento gerado automaticamente'
    FROM UTILIZADOR u
    CROSS JOIN (SELECT level AS n FROM DUAL CONNECT BY level <= CEIL(p_quantidade / v_utilizadores))
    FETCH FIRST p_quantidade ROWS ONLY;

    COMMIT;
END;
/

-- Executar os geradores
-- Fase 3: mais volume, para analisar as queries (EXPLAIN PLAN), os indices e o
-- expurgo de historico (na fase 2 eram 320 voos, 5 000 reservas e 100 000 eventos):
--   3 200 voos: 8 por dia, desde ha 380 dias ate daqui a 20 dias
--   50 000 tentativas de reserva
--   1 000 000 de eventos nos ultimos 3 anos (os mais antigos vao para o historico)
BEGIN
    SP_GERAR_VOOS(TRUNC(SYSDATE) - 380, 400, 8);
    SP_GERAR_RESERVAS(50000);
    SP_GERAR_EVENTOS(1000000, 3 * 365);
END;
/

-- Resumo: número de registos por tabela
PROMPT >>> Resumo do carregamento
SELECT 'AEROPORTO'         AS tabela, COUNT(*) AS registos FROM AEROPORTO         UNION ALL
SELECT 'PASSAGEIRO',                  COUNT(*)             FROM PASSAGEIRO        UNION ALL
SELECT 'PERFIL',                      COUNT(*)             FROM PERFIL            UNION ALL
SELECT 'PERMISSAO',                   COUNT(*)             FROM PERMISSAO         UNION ALL
SELECT 'PERFIL_PERMISSAO',            COUNT(*)             FROM PERFIL_PERMISSAO  UNION ALL
SELECT 'UTILIZADOR',                  COUNT(*)             FROM UTILIZADOR        UNION ALL
SELECT 'UTILIZADOR_PERFIL',           COUNT(*)             FROM UTILIZADOR_PERFIL UNION ALL
SELECT 'TIPO_AVIAO',                  COUNT(*)             FROM TIPO_AVIAO        UNION ALL
SELECT 'AVIAO',                       COUNT(*)             FROM AVIAO             UNION ALL
SELECT 'ROTA',                        COUNT(*)             FROM ROTA              UNION ALL
SELECT 'VOO',                         COUNT(*)             FROM VOO               UNION ALL
SELECT 'RESERVA',                     COUNT(*)             FROM RESERVA           UNION ALL
SELECT 'BILHETE',                     COUNT(*)             FROM BILHETE           UNION ALL
SELECT 'PAGAMENTO',                   COUNT(*)             FROM PAGAMENTO         UNION ALL
SELECT 'EVENTO_SISTEMA',              COUNT(*)             FROM EVENTO_SISTEMA    UNION ALL
SELECT 'LOG_ERRO',                    COUNT(*)             FROM LOG_ERRO;


-- Espaco ocupado por cada tabela e indice (como no exercicio das aulas 2 e 3).
-- Serve para confirmar a estimativa de crescimento do relatorio.
PROMPT >>> Espaco ocupado (USER_SEGMENTS)
SELECT segment_name, segment_type, tablespace_name,
       ROUND(bytes / 1024) AS kb, extents
FROM USER_SEGMENTS
WHERE tablespace_name LIKE 'TS_ALGARSKY%'
ORDER BY bytes DESC, segment_name;
