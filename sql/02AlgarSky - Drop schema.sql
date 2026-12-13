-- Remove primeiro a materialized view, as views e o package de sessao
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
    TYPE t_view_list IS TABLE OF VARCHAR2(50);
    v_views t_view_list := t_view_list(
        'V_OCUPACAO_VOOS',
        'V_RANKING_ROTAS',
        'V_RANKING_DESTINOS',
        'V_CANCELAMENTOS_MENSAIS',
        'V_ALERTA_QUEBRA_PROCURA'
    );
BEGIN
    FOR i IN 1..v_views.COUNT LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP VIEW ' || v_views(i);
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE != -942 THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/

BEGIN
    EXECUTE IMMEDIATE 'DROP PACKAGE PKG_SESSAO';
EXCEPTION
    WHEN OTHERS THEN
        IF SQLCODE != -4043 THEN
            RAISE;
        END IF;
END;
/

-- Apaga as tabelas pela ordem inversa das dependencias (filhas primeiro)
DECLARE
    TYPE t_tab_list IS TABLE OF VARCHAR2(50);
    v_tables t_tab_list := t_tab_list(
        -- Auditoria e historico
        'AUDITORIA',
        'EVENTO_SISTEMA_HIST',
        -- Logs de erros e external tables
        'LOG_ERRO',
        'EXT_AEROPORTO',
        'EXT_PASSAGEIRO',
        -- Tabelas da aplicacao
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
