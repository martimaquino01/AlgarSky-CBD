-- Fase 3: a materialized view tem de ser apagada com DROP MATERIALIZED VIEW
BEGIN
    EXECUTE IMMEDIATE 'DROP MATERIALIZED VIEW MV_RECEITAS_MENSAIS';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -12003 THEN
            RAISE;
        END IF;
END;
/

DECLARE
    TYPE t_tab_list IS TABLE OF VARCHAR2(50);
    v_tables t_tab_list := t_tab_list(
        -- Fase 3: auditoria e historico do expurgo
        'AUDITORIA',
        'EVENTO_SISTEMA_HIST',
        -- Fase 2: tabela de logs de erros e external tables do carregamento
        'LOG_ERRO',
        'EXT_AEROPORTO',
        'EXT_PASSAGEIRO',
        -- Fase 1
        'PAGAMENTO',
        'BILHETE',
        'RESERVA',
        'VOO',
        'ROTA',
        'AVIAO',
        'EVENTO_SISTEMA',
        'PERFIL_PERMISSAO',
        'UTILIZADOR_PERFIL',
        'TIPO_AVIAO',
        'AEROPORTO',
        'PASSAGEIRO',
        'PERMISSAO',
        'PERFIL',
        'UTILIZADOR'
    );
BEGIN
    FOR i IN 1..v_tables.COUNT LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP TABLE ' || v_tables(i) || ' CASCADE CONSTRAINTS PURGE';
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE != -942 THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/
