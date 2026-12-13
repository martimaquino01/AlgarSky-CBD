-- A materialized view tem de sair antes de apagar a tablespace DATA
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
    TYPE t_ts_list IS TABLE OF VARCHAR2(50);
    -- Apagamos DATA antes de IDX, senao da ORA-02429 por causa dos indices das PK
    v_ts t_ts_list := t_ts_list(
        'TS_ALGARSKY_HIST',
        'TS_ALGARSKY_DATA',
        'TS_ALGARSKY_IDX'
    );
BEGIN
    FOR i IN 1..v_ts.COUNT LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP TABLESPACE ' || v_ts(i) || ' INCLUDING CONTENTS AND DATAFILES CASCADE CONSTRAINTS';
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE != -959 THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/

-- Tablespaces com auto-crescimento e limite maximo
CREATE TABLESPACE ts_algarsky_data
    DATAFILE 'ts_algarsky_data01.dbf' SIZE 100M
    AUTOEXTEND ON NEXT 50M MAXSIZE 2G;

CREATE TABLESPACE ts_algarsky_idx
    DATAFILE 'ts_algarsky_idx01.dbf' SIZE 100M
    AUTOEXTEND ON NEXT 50M MAXSIZE 2G;

-- Guarda as tabelas de historico e auditoria (EVENTO_SISTEMA, EVENTO_SISTEMA_HIST,
-- LOG_ERRO e AUDITORIA); como crescem muito, leva um limite maior
CREATE TABLESPACE ts_algarsky_hist
    DATAFILE 'ts_algarsky_hist01.dbf' SIZE 150M
    AUTOEXTEND ON NEXT 50M MAXSIZE 4G;
