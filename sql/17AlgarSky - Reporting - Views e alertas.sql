-- 17 - Fase 3: views de reporting
-- Agregacoes (SUM, COUNT, AVG), rankings (RANK, DENSE_RANK) e alertas.
-- Antes, com o SYSTEM: GRANT CREATE VIEW, CREATE MATERIALIZED VIEW TO BSCBD;

-- Ocupacao de cada voo (RR01) e alerta a partir dos 90% (RR05).
-- Da o mesmo que FN_TAXA_OCUPACAO, mas calcula todos os voos de uma vez.
CREATE OR REPLACE VIEW V_OCUPACAO_VOOS AS
SELECT v.id_voo,
       o.codigo || ' -> ' || d.codigo                           AS rota,
       v.data_partida_prevista                                  AS partida,
       v.estado,
       t.capacidade_maxima                                      AS capacidade,
       COUNT(b.id_bilhete)                                      AS lugares_ocupados,
       ROUND(COUNT(b.id_bilhete) * 100 / t.capacidade_maxima, 1) AS ocupacao_pct,
       CASE WHEN COUNT(b.id_bilhete) * 100 / t.capacidade_maxima >= 90
            THEN 'ALERTA: OCUPACAO ELEVADA'
            ELSE 'OK'
       END                                                      AS alerta
FROM VOO v
JOIN ROTA r       ON r.id_rota = v.id_rota
JOIN AEROPORTO o  ON o.id_aeroporto = r.id_aeroporto_origem
JOIN AEROPORTO d  ON d.id_aeroporto = r.id_aeroporto_destino
JOIN AVIAO a      ON a.id_aviao = v.id_aviao
JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
LEFT JOIN BILHETE b ON b.id_voo = v.id_voo AND b.estado <> 'CANCELADO'
GROUP BY v.id_voo, o.codigo, d.codigo, v.data_partida_prevista, v.estado, t.capacidade_maxima;

-- Rotas mais procuradas (RR02). RANK salta lugares nos empates (1, 1, 3)
-- e DENSE_RANK nao salta (1, 1, 2).
CREATE OR REPLACE VIEW V_RANKING_ROTAS AS
SELECT o.codigo || ' -> ' || d.codigo                  AS rota,
       COUNT(DISTINCT v.id_voo)                        AS voos,
       COUNT(b.id_bilhete)                             AS bilhetes,
       SUM(b.preco)                                    AS receita,
       ROUND(AVG(b.preco), 2)                          AS preco_medio,
       RANK()       OVER (ORDER BY COUNT(b.id_bilhete) DESC) AS ranking_bilhetes,
       DENSE_RANK() OVER (ORDER BY SUM(b.preco) DESC)        AS ranking_receita
FROM BILHETE b
JOIN VOO v       ON v.id_voo = b.id_voo
JOIN ROTA r      ON r.id_rota = v.id_rota
JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
WHERE b.estado <> 'CANCELADO'
GROUP BY o.codigo, d.codigo;

-- Destinos mais procurados a partir de cada aeroporto
-- (com PARTITION BY o ranking recomeca em cada origem).
CREATE OR REPLACE VIEW V_RANKING_DESTINOS AS
SELECT o.codigo                                          AS origem,
       d.codigo                                          AS destino,
       d.cidade                                          AS cidade_destino,
       COUNT(b.id_bilhete)                               AS bilhetes,
       RANK() OVER (PARTITION BY o.codigo ORDER BY COUNT(b.id_bilhete) DESC) AS posicao
FROM BILHETE b
JOIN VOO v       ON v.id_voo = b.id_voo
JOIN ROTA r      ON r.id_rota = v.id_rota
JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
WHERE b.estado <> 'CANCELADO'
GROUP BY o.codigo, d.codigo, d.cidade;

-- Receitas por mes (RR03). O resultado fica guardado e so volta a ser
-- calculado com: EXEC DBMS_MVIEW.REFRESH('MV_RECEITAS_MENSAIS');
BEGIN
    EXECUTE IMMEDIATE 'DROP MATERIALIZED VIEW MV_RECEITAS_MENSAIS';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -12003 THEN
            RAISE;
        END IF;
END;
/

CREATE MATERIALIZED VIEW MV_RECEITAS_MENSAIS
TABLESPACE ts_algarsky_data
BUILD IMMEDIATE
REFRESH COMPLETE ON DEMAND
AS
SELECT TO_CHAR(data_pagamento, 'YYYY-MM')                                 AS mes,
       COUNT(*)                                                           AS pagamentos,
       SUM(CASE WHEN estado = 'CONCLUIDO' THEN valor ELSE 0 END)          AS receita,
       ROUND(AVG(CASE WHEN estado = 'CONCLUIDO' THEN valor END), 2)       AS valor_medio,
       SUM(CASE WHEN estado = 'REEMBOLSADO' THEN valor ELSE 0 END)        AS reembolsado,
       RANK() OVER (ORDER BY SUM(CASE WHEN estado = 'CONCLUIDO' THEN valor ELSE 0 END) DESC) AS ranking_receita
FROM PAGAMENTO
GROUP BY TO_CHAR(data_pagamento, 'YYYY-MM');

-- Reservas e cancelamentos por mes (RR04), com a taxa e o ranking dos meses.
CREATE OR REPLACE VIEW V_CANCELAMENTOS_MENSAIS AS
SELECT TO_CHAR(data_reserva, 'YYYY-MM')                                        AS mes,
       COUNT(*)                                                                AS reservas,
       SUM(CASE WHEN estado = 'CANCELADA' THEN 1 ELSE 0 END)                   AS canceladas,
       ROUND(SUM(CASE WHEN estado = 'CANCELADA' THEN 1 ELSE 0 END) * 100 / COUNT(*), 1) AS taxa_cancelamento_pct,
       DENSE_RANK() OVER (ORDER BY SUM(CASE WHEN estado = 'CANCELADA' THEN 1 ELSE 0 END) DESC) AS ranking
FROM RESERVA
GROUP BY TO_CHAR(data_reserva, 'YYYY-MM');

-- Alerta de risco: rotas cujos bilhetes dos ultimos 30 dias cairam 30% ou
-- mais em relacao aos 30 dias anteriores.
CREATE OR REPLACE VIEW V_ALERTA_QUEBRA_PROCURA AS
SELECT rota,
       bilhetes_30_dias_anteriores,
       bilhetes_ultimos_30_dias,
       CASE WHEN bilhetes_30_dias_anteriores > 0
            THEN ROUND((bilhetes_ultimos_30_dias - bilhetes_30_dias_anteriores) * 100
                       / bilhetes_30_dias_anteriores, 1)
       END AS variacao_pct,
       CASE WHEN bilhetes_ultimos_30_dias <= bilhetes_30_dias_anteriores * 0.7
            THEN 'ALERTA: QUEBRA BRUSCA NA PROCURA'
            ELSE 'OK'
       END AS alerta
FROM (
    SELECT o.codigo || ' -> ' || d.codigo AS rota,
           SUM(CASE WHEN v.data_partida_prevista >= TRUNC(SYSDATE) - 60
                     AND v.data_partida_prevista <  TRUNC(SYSDATE) - 30 THEN 1 ELSE 0 END) AS bilhetes_30_dias_anteriores,
           SUM(CASE WHEN v.data_partida_prevista >= TRUNC(SYSDATE) - 30
                     AND v.data_partida_prevista <  TRUNC(SYSDATE)      THEN 1 ELSE 0 END) AS bilhetes_ultimos_30_dias
    FROM BILHETE b
    JOIN VOO v       ON v.id_voo = b.id_voo
    JOIN ROTA r      ON r.id_rota = v.id_rota
    JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
    JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
    WHERE b.estado <> 'CANCELADO'
      AND v.data_partida_prevista >= TRUNC(SYSDATE) - 60
      AND v.data_partida_prevista <  TRUNC(SYSDATE)
    GROUP BY o.codigo, d.codigo
);


-- Verificacao: views criadas e estado
SELECT object_name, object_type, status
FROM USER_OBJECTS
WHERE object_type IN ('VIEW', 'MATERIALIZED VIEW')
ORDER BY object_type, object_name;
