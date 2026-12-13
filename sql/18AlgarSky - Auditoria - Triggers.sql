-- 18 - Fase 3: auditoria
-- Um trigger em cada tabela principal (UTILIZADOR, PASSAGEIRO, VOO, RESERVA,
-- BILHETE e PAGAMENTO) guarda os INSERT, UPDATE e DELETE em AUDITORIA.
-- O quem e o quando vem dos DEFAULT da tabela (USER, SYSTIMESTAMP e o id do
-- utilizador que a camada 2 guarda na sessao); o trigger so passa a linha
-- antiga (:OLD) e a nova (:NEW).
-- O trigger corre na mesma transacao: se houver ROLLBACK, a auditoria tambem
-- e desfeita. Escreve direto na tabela (sem a camada 1) para ser rapido.

-- Data em texto para a auditoria
CREATE OR REPLACE FUNCTION FN_AUD_DATA (p_data IN DATE) RETURN VARCHAR2 IS
BEGIN
    RETURN TO_CHAR(p_data, 'YYYY-MM-DD HH24:MI:SS');
END;
/

-- Insere uma linha em AUDITORIA. A operacao vem ja em texto porque
-- INSERTING, UPDATING e DELETING so funcionam dentro do trigger.
CREATE OR REPLACE PROCEDURE SP_REGISTAR_AUDITORIA (
    p_tabela     IN VARCHAR2,
    p_operacao   IN VARCHAR2,
    p_id_registo IN NUMBER,
    p_antiga     IN VARCHAR2,
    p_nova       IN VARCHAR2
) IS
BEGIN
    INSERT INTO AUDITORIA (tabela, operacao, id_registo, linha_antiga, linha_nova)
    VALUES (p_tabela, p_operacao, p_id_registo, SUBSTR(p_antiga, 1, 4000), SUBSTR(p_nova, 1, 4000));
END;
/

-- UTILIZADOR (sem o hash da palavra-passe)
CREATE OR REPLACE TRIGGER TRG_AUD_UTILIZADOR
AFTER INSERT OR UPDATE OR DELETE ON UTILIZADOR
FOR EACH ROW
DECLARE
    v_antiga VARCHAR2(4000);
    v_nova   VARCHAR2(4000);
BEGIN
    IF UPDATING OR DELETING THEN
        v_antiga := 'id_utilizador=' || :OLD.id_utilizador || '; email=' || :OLD.email
                 || '; ativo=' || :OLD.ativo;
    END IF;
    IF INSERTING OR UPDATING THEN
        v_nova := 'id_utilizador=' || :NEW.id_utilizador || '; email=' || :NEW.email
               || '; ativo=' || :NEW.ativo;
    END IF;
    SP_REGISTAR_AUDITORIA('UTILIZADOR',
        CASE WHEN INSERTING THEN 'INSERT' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END,
        NVL(:NEW.id_utilizador, :OLD.id_utilizador), v_antiga, v_nova);
END;
/

-- PASSAGEIRO
CREATE OR REPLACE TRIGGER TRG_AUD_PASSAGEIRO
AFTER INSERT OR UPDATE OR DELETE ON PASSAGEIRO
FOR EACH ROW
DECLARE
    v_antiga VARCHAR2(4000);
    v_nova   VARCHAR2(4000);
BEGIN
    IF UPDATING OR DELETING THEN
        v_antiga := 'id_passageiro=' || :OLD.id_passageiro || '; nome=' || :OLD.nome
                 || '; email=' || :OLD.email || '; documento=' || :OLD.documento_identificacao
                 || '; data_nascimento=' || FN_AUD_DATA(:OLD.data_nascimento);
    END IF;
    IF INSERTING OR UPDATING THEN
        v_nova := 'id_passageiro=' || :NEW.id_passageiro || '; nome=' || :NEW.nome
               || '; email=' || :NEW.email || '; documento=' || :NEW.documento_identificacao
               || '; data_nascimento=' || FN_AUD_DATA(:NEW.data_nascimento);
    END IF;
    SP_REGISTAR_AUDITORIA('PASSAGEIRO',
        CASE WHEN INSERTING THEN 'INSERT' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END,
        NVL(:NEW.id_passageiro, :OLD.id_passageiro), v_antiga, v_nova);
END;
/

-- VOO
CREATE OR REPLACE TRIGGER TRG_AUD_VOO
AFTER INSERT OR UPDATE OR DELETE ON VOO
FOR EACH ROW
DECLARE
    v_antiga VARCHAR2(4000);
    v_nova   VARCHAR2(4000);
BEGIN
    IF UPDATING OR DELETING THEN
        v_antiga := 'id_voo=' || :OLD.id_voo || '; id_rota=' || :OLD.id_rota || '; id_aviao=' || :OLD.id_aviao
                 || '; partida_prevista=' || FN_AUD_DATA(:OLD.data_partida_prevista)
                 || '; chegada_prevista=' || FN_AUD_DATA(:OLD.data_chegada_prevista)
                 || '; partida_real=' || FN_AUD_DATA(:OLD.data_partida_real)
                 || '; chegada_real=' || FN_AUD_DATA(:OLD.data_chegada_real)
                 || '; estado=' || :OLD.estado;
    END IF;
    IF INSERTING OR UPDATING THEN
        v_nova := 'id_voo=' || :NEW.id_voo || '; id_rota=' || :NEW.id_rota || '; id_aviao=' || :NEW.id_aviao
               || '; partida_prevista=' || FN_AUD_DATA(:NEW.data_partida_prevista)
               || '; chegada_prevista=' || FN_AUD_DATA(:NEW.data_chegada_prevista)
               || '; partida_real=' || FN_AUD_DATA(:NEW.data_partida_real)
               || '; chegada_real=' || FN_AUD_DATA(:NEW.data_chegada_real)
               || '; estado=' || :NEW.estado;
    END IF;
    SP_REGISTAR_AUDITORIA('VOO',
        CASE WHEN INSERTING THEN 'INSERT' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END,
        NVL(:NEW.id_voo, :OLD.id_voo), v_antiga, v_nova);
END;
/

-- RESERVA
CREATE OR REPLACE TRIGGER TRG_AUD_RESERVA
AFTER INSERT OR UPDATE OR DELETE ON RESERVA
FOR EACH ROW
DECLARE
    v_antiga VARCHAR2(4000);
    v_nova   VARCHAR2(4000);
BEGIN
    IF UPDATING OR DELETING THEN
        v_antiga := 'id_reserva=' || :OLD.id_reserva || '; id_passageiro=' || :OLD.id_passageiro
                 || '; data_reserva=' || FN_AUD_DATA(:OLD.data_reserva) || '; estado=' || :OLD.estado;
    END IF;
    IF INSERTING OR UPDATING THEN
        v_nova := 'id_reserva=' || :NEW.id_reserva || '; id_passageiro=' || :NEW.id_passageiro
               || '; data_reserva=' || FN_AUD_DATA(:NEW.data_reserva) || '; estado=' || :NEW.estado;
    END IF;
    SP_REGISTAR_AUDITORIA('RESERVA',
        CASE WHEN INSERTING THEN 'INSERT' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END,
        NVL(:NEW.id_reserva, :OLD.id_reserva), v_antiga, v_nova);
END;
/

-- BILHETE
CREATE OR REPLACE TRIGGER TRG_AUD_BILHETE
AFTER INSERT OR UPDATE OR DELETE ON BILHETE
FOR EACH ROW
DECLARE
    v_antiga VARCHAR2(4000);
    v_nova   VARCHAR2(4000);
BEGIN
    IF UPDATING OR DELETING THEN
        v_antiga := 'id_bilhete=' || :OLD.id_bilhete || '; id_reserva=' || :OLD.id_reserva
                 || '; id_voo=' || :OLD.id_voo || '; lugar=' || :OLD.lugar
                 || '; preco=' || :OLD.preco || '; estado=' || :OLD.estado;
    END IF;
    IF INSERTING OR UPDATING THEN
        v_nova := 'id_bilhete=' || :NEW.id_bilhete || '; id_reserva=' || :NEW.id_reserva
               || '; id_voo=' || :NEW.id_voo || '; lugar=' || :NEW.lugar
               || '; preco=' || :NEW.preco || '; estado=' || :NEW.estado;
    END IF;
    SP_REGISTAR_AUDITORIA('BILHETE',
        CASE WHEN INSERTING THEN 'INSERT' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END,
        NVL(:NEW.id_bilhete, :OLD.id_bilhete), v_antiga, v_nova);
END;
/

-- PAGAMENTO
CREATE OR REPLACE TRIGGER TRG_AUD_PAGAMENTO
AFTER INSERT OR UPDATE OR DELETE ON PAGAMENTO
FOR EACH ROW
DECLARE
    v_antiga VARCHAR2(4000);
    v_nova   VARCHAR2(4000);
BEGIN
    IF UPDATING OR DELETING THEN
        v_antiga := 'id_pagamento=' || :OLD.id_pagamento || '; id_reserva=' || :OLD.id_reserva
                 || '; data_pagamento=' || FN_AUD_DATA(:OLD.data_pagamento) || '; valor=' || :OLD.valor
                 || '; metodo=' || :OLD.metodo || '; estado=' || :OLD.estado;
    END IF;
    IF INSERTING OR UPDATING THEN
        v_nova := 'id_pagamento=' || :NEW.id_pagamento || '; id_reserva=' || :NEW.id_reserva
               || '; data_pagamento=' || FN_AUD_DATA(:NEW.data_pagamento) || '; valor=' || :NEW.valor
               || '; metodo=' || :NEW.metodo || '; estado=' || :NEW.estado;
    END IF;
    SP_REGISTAR_AUDITORIA('PAGAMENTO',
        CASE WHEN INSERTING THEN 'INSERT' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END,
        NVL(:NEW.id_pagamento, :OLD.id_pagamento), v_antiga, v_nova);
END;
/


-- Verificacao: triggers criados e estado
SELECT trigger_name, table_name, triggering_event, status
FROM USER_TRIGGERS
WHERE trigger_name LIKE 'TRG\_AUD\_%' ESCAPE '\'
ORDER BY table_name;
