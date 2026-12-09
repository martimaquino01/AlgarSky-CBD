-- 12 - Camada 2: pagamentos, cancelamentos e taxa de ocupacao
-- Regista um pagamento de uma reserva. Permissão: GERIR_RESERVAS.
-- Regras: a reserva existe e está PENDENTE; tem bilhetes válidos; valor não
-- superior ao montante em falta. Quando a reserva fica totalmente paga passa
-- de PENDENTE para CONFIRMADA. Um cliente só paga as reservas do seu próprio
-- passageiro.
-- "Método válido" (CHECK ck_pagamento_metodo) e "valor > 0" (CHECK
-- ck_pagamento_valor) já são constraints: a camada 1 valida-as.
CREATE OR REPLACE PROCEDURE SP_REGISTAR_PAGAMENTO (
    p_id_utilizador IN  NUMBER,
    p_id_reserva    IN  NUMBER,
    p_valor         IN  NUMBER,
    p_metodo        IN  VARCHAR2,
    p_id_pagamento  OUT NUMBER
) IS
    c_origem     CONSTANT VARCHAR2(30) := 'SP_REGISTAR_PAGAMENTO';
    v_metodo     VARCHAR2(4000) := UPPER(TRIM(p_metodo));
    v_estado     VARCHAR2(20);
    v_email      PASSAGEIRO.email%TYPE;
    v_total      NUMBER;
    v_pago       NUMBER;
    v_em_falta   NUMBER;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_RESERVAS');

    SELECT MAX(r.estado), MAX(p.email) INTO v_estado, v_email
    FROM RESERVA r
    JOIN PASSAGEIRO p ON p.id_passageiro = r.id_passageiro
    WHERE r.id_reserva = p_id_reserva;
    IF v_estado IS NULL THEN
        SP_ERRO(c_origem, -20010, 'A reserva ' || p_id_reserva || ' nao existe.');
    END IF;
    SP_VALIDAR_ACESSO_PASSAGEIRO(c_origem, p_id_utilizador, v_email);

    -- Bloqueia a linha da reserva ate ao fim da transacao (row lock TX). Dois
    -- pagamentos feitos ao mesmo tempo para esta reserva esperam um pelo outro,
    -- por isso o montante em falta calculado abaixo esta sempre certo.
    SELECT estado INTO v_estado FROM RESERVA WHERE id_reserva = p_id_reserva FOR UPDATE;

    IF v_estado <> 'PENDENTE' THEN
        SP_ERRO(c_origem, -20010, 'So e possivel pagar reservas PENDENTES (a reserva '
                || p_id_reserva || ' esta ' || v_estado || ').');
    END IF;

    SELECT NVL(SUM(preco), 0) INTO v_total
    FROM BILHETE
    WHERE id_reserva = p_id_reserva AND estado = 'VALIDO';
    IF v_total = 0 THEN
        SP_ERRO(c_origem, -20010, 'A reserva ' || p_id_reserva || ' nao tem bilhetes validos para pagar.');
    END IF;

    SELECT NVL(SUM(valor), 0) INTO v_pago
    FROM PAGAMENTO
    WHERE id_reserva = p_id_reserva AND estado = 'CONCLUIDO';
    v_em_falta := v_total - v_pago;

    IF p_valor > v_em_falta THEN
        SP_ERRO(c_origem, -20010, 'O valor ' || TO_CHAR(p_valor, 'FM999999990.00')
                || ' e superior ao montante em falta (' || TO_CHAR(v_em_falta, 'FM999999990.00') || ').');
    END IF;

    SP_TABELA_INSERIR('PAGAMENTO',
        T_LISTA('id_reserva', 'valor', 'metodo', 'estado'),
        T_LISTA(TO_CHAR(p_id_reserva), TO_CHAR(p_valor), v_metodo, 'CONCLUIDO'),
        p_id_pagamento);

    -- fluxo de estados: totalmente paga -> CONFIRMADA
    IF p_valor = v_em_falta THEN
        SP_TABELA_ATUALIZAR('RESERVA', T_LISTA('id_reserva', 'estado'),
                            T_LISTA(TO_CHAR(p_id_reserva), 'CONFIRMADA'));
    END IF;

    SP_REGISTAR_EVENTO(p_id_utilizador, 'REGISTAR_PAGAMENTO',
        'Pagamento ' || p_id_pagamento || ' de ' || TO_CHAR(p_valor, 'FM999999990.00') || ' (' || v_metodo
        || ') na reserva ' || p_id_reserva || '; em falta: ' || TO_CHAR(v_em_falta - p_valor, 'FM999999990.00'));
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/

-- Cancela uma reserva. Permissão: GERIR_RESERVAS.
-- Regras: a reserva existe e não está cancelada; um cliente só cancela as
-- reservas do seu próprio passageiro; nenhum voo da reserva já partiu nem tem
-- a hora de partida prevista no passado (não se cancelam reservas de voos que
-- já aconteceram, mesmo que o estado do voo não tenha sido atualizado).
-- Os bilhetes válidos passam a CANCELADO (o lugar fica livre) e os pagamentos
-- concluídos passam a REEMBOLSADO. O evento guarda a data do cancelamento (RR04).
CREATE OR REPLACE PROCEDURE SP_CANCELAR_RESERVA (
    p_id_utilizador IN NUMBER,
    p_id_reserva    IN NUMBER
) IS
    c_origem      CONSTANT VARCHAR2(30) := 'SP_CANCELAR_RESERVA';
    v_estado      VARCHAR2(20);
    v_email       PASSAGEIRO.email%TYPE;
    v_total       NUMBER;
    v_bilhetes    NUMBER := 0;
    v_reembolsos  NUMBER := 0;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_RESERVAS');

    SELECT MAX(r.estado), MAX(p.email) INTO v_estado, v_email
    FROM RESERVA r
    JOIN PASSAGEIRO p ON p.id_passageiro = r.id_passageiro
    WHERE r.id_reserva = p_id_reserva;
    IF v_estado IS NULL THEN
        SP_ERRO(c_origem, -20010, 'A reserva ' || p_id_reserva || ' nao existe.');
    END IF;
    SP_VALIDAR_ACESSO_PASSAGEIRO(c_origem, p_id_utilizador, v_email);

    IF v_estado = 'CANCELADA' THEN
        SP_ERRO(c_origem, -20010, 'A reserva ' || p_id_reserva || ' ja esta cancelada.');
    END IF;

    SELECT COUNT(*) INTO v_total
    FROM BILHETE b
    JOIN VOO v ON v.id_voo = b.id_voo
    WHERE b.id_reserva = p_id_reserva
      AND b.estado <> 'CANCELADO'
      AND (v.data_partida_prevista <= SYSDATE          -- voo que ja devia ter partido
           OR v.estado IN ('EM_CURSO', 'CONCLUIDO')    -- voo que ja partiu
           OR b.estado = 'UTILIZADO');
    IF v_total > 0 THEN
        SP_ERRO(c_origem, -20010, 'Nao e possivel cancelar a reserva ' || p_id_reserva
                || ': tem voos que ja partiram ou cuja data ja passou.');
    END IF;

    FOR b IN (SELECT id_bilhete FROM BILHETE WHERE id_reserva = p_id_reserva AND estado = 'VALIDO') LOOP
        SP_TABELA_ATUALIZAR('BILHETE', T_LISTA('id_bilhete', 'estado'),
                            T_LISTA(TO_CHAR(b.id_bilhete), 'CANCELADO'));
        v_bilhetes := v_bilhetes + 1;
    END LOOP;

    FOR pag IN (SELECT id_pagamento FROM PAGAMENTO WHERE id_reserva = p_id_reserva AND estado = 'CONCLUIDO') LOOP
        SP_TABELA_ATUALIZAR('PAGAMENTO', T_LISTA('id_pagamento', 'estado'),
                            T_LISTA(TO_CHAR(pag.id_pagamento), 'REEMBOLSADO'));
        v_reembolsos := v_reembolsos + 1;
    END LOOP;

    SP_TABELA_ATUALIZAR('RESERVA', T_LISTA('id_reserva', 'estado'),
                        T_LISTA(TO_CHAR(p_id_reserva), 'CANCELADA'));

    SP_REGISTAR_EVENTO(p_id_utilizador, 'CANCELAR_RESERVA',
        'Reserva ' || p_id_reserva || ' cancelada: ' || v_bilhetes || ' bilhete(s) cancelado(s), '
        || v_reembolsos || ' pagamento(s) reembolsado(s)');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/

-- Percentagem de lugares ocupados (bilhetes não cancelados) de um voo.
-- Pode ser usada em consultas (RR01 e RR05)
CREATE OR REPLACE FUNCTION FN_TAXA_OCUPACAO (p_id_voo IN NUMBER) RETURN NUMBER IS
    c_origem     CONSTANT VARCHAR2(30) := 'FN_TAXA_OCUPACAO';
    v_capacidade NUMBER;
    v_ocupados   NUMBER;
BEGIN
    SELECT MAX(t.capacidade_maxima) INTO v_capacidade
    FROM VOO v
    JOIN AVIAO a      ON a.id_aviao = v.id_aviao
    JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
    WHERE v.id_voo = p_id_voo;

    IF v_capacidade IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O voo ' || p_id_voo || ' nao existe.');
    END IF;

    SELECT COUNT(*) INTO v_ocupados
    FROM BILHETE
    WHERE id_voo = p_id_voo AND estado <> 'CANCELADO';

    RETURN ROUND(v_ocupados * 100 / v_capacidade, 1);
END;
/


-- Verificação: lista objetos com erros de compilação
SELECT object_name, object_type, status
FROM USER_OBJECTS
WHERE status = 'INVALID'
  AND object_type IN ('PROCEDURE', 'FUNCTION', 'TYPE')
  AND (object_name LIKE 'SP\_%' ESCAPE '\' OR object_name LIKE 'FN\_%' ESCAPE '\' OR object_name = 'T_LISTA')
ORDER BY object_name;
