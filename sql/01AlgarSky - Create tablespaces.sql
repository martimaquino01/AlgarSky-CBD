-- Fase 3: a materialized view tem de ser apagada antes da tablespace DATA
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
    -- DATA antes de IDX: apagar IDX primeiro dava ORA-02429 (indices das PK)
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

-- Auto-crescimento com limite maximo (como nos slides). A gestao local dos
-- extents e o ASSM (SEGMENT SPACE MANAGEMENT AUTO) ja sao o default do Oracle.
CREATE TABLESPACE ts_algarsky_data
    DATAFILE 'ts_algarsky_data01.dbf' SIZE 100M
    AUTOEXTEND ON NEXT 50M MAXSIZE 2G;

CREATE TABLESPACE ts_algarsky_idx
    DATAFILE 'ts_algarsky_idx01.dbf' SIZE 100M
    AUTOEXTEND ON NEXT 50M MAXSIZE 2G;

-- Historico (EVENTO_SISTEMA e LOG_ERRO): e o que mais cresce, por isso tem limite maior
CREATE TABLESPACE ts_algarsky_hist
    DATAFILE 'ts_algarsky_hist01.dbf' SIZE 150M
    AUTOEXTEND ON NEXT 50M MAXSIZE 4G;
