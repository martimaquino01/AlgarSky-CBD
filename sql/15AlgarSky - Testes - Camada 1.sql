-- 15 - Testes da camada 1
SET SERVEROUTPUT ON SIZE UNLIMITED

PROMPT >>> A. TESTES DA CAMADA 1 (SP_TABELA_INSERIR / ATUALIZAR / REMOVER)

DECLARE
    v_id     NUMBER;
    v_id_svq NUMBER;
BEGIN
    -- A01: INSERT válido
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidade', 'pais'),
                          T_LISTA('SVQ', 'Aeropuerto de Sevilla', 'Sevilha', 'Espanha'), v_id_svq);
        DBMS_OUTPUT.PUT_LINE('A01 [OK]    INSERT valido: aeroporto SVQ criado com id ' || v_id_svq);
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A01 [FALHA] ' || SQLERRM);
    END;

    -- A02: tabela não existe
    BEGIN
        SP_TABELA_INSERIR('AEROPORTOS', T_LISTA('codigo'), T_LISTA('XXX'), v_id);
        DBMS_OUTPUT.PUT_LINE('A02 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A02 [OK]    Tabela inexistente -> ' || SQLERRM);
    END;

    -- A03: coluna não existe
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidadeX', 'pais'),
                          T_LISTA('XAA', 'Teste', 'Teste', 'Teste'), v_id);
        DBMS_OUTPUT.PUT_LINE('A03 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A03 [OK]    Coluna inexistente -> ' || SQLERRM);
    END;

    -- A04: número de colunas diferente do número de valores
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome'), T_LISTA('XAB'), v_id);
        DBMS_OUTPUT.PUT_LINE('A04 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A04 [OK]    Listas de tamanhos diferentes -> ' || SQLERRM);
    END;

    -- A05: falta uma coluna obrigatória (pais)
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidade'),
                          T_LISTA('XAC', 'Teste', 'Teste'), v_id);
        DBMS_OUTPUT.PUT_LINE('A05 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A05 [OK]    Coluna obrigatoria em falta -> ' || SQLERRM);
    END;

    -- A06: valor nulo numa coluna NOT NULL
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidade', 'pais'),
                          T_LISTA('XAD', NULL, 'Teste', 'Teste'), v_id);
        DBMS_OUTPUT.PUT_LINE('A06 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A06 [OK]    NOT NULL -> ' || SQLERRM);
    END;

    -- A07: tipo de dados - texto numa coluna numérica
    BEGIN
        SP_TABELA_INSERIR('TIPO_AVIAO', T_LISTA('designacao', 'fabricante', 'capacidade_maxima'),
                          T_LISTA('Teste 1', 'Teste', 'cem'), v_id);
        DBMS_OUTPUT.PUT_LINE('A07 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A07 [OK]    Numero invalido -> ' || SQLERRM);
    END;

    -- A08: tipo de dados - número maior do que NUMBER(4)
    BEGIN
        SP_TABELA_INSERIR('TIPO_AVIAO', T_LISTA('designacao', 'fabricante', 'capacidade_maxima'),
                          T_LISTA('Teste 2', 'Teste', '12345'), v_id);
        DBMS_OUTPUT.PUT_LINE('A08 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A08 [OK]    Numero demasiado grande -> ' || SQLERRM);
    END;

    -- A09: tipo de dados - texto maior do que VARCHAR2(3)
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidade', 'pais'),
                          T_LISTA('SEVL', 'Teste', 'Teste', 'Teste'), v_id);
        DBMS_OUTPUT.PUT_LINE('A09 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A09 [OK]    Texto demasiado longo -> ' || SQLERRM);
    END;

    -- A10: tipo de dados - data inválida
    BEGIN
        SP_TABELA_INSERIR('PASSAGEIRO', T_LISTA('nome', 'email', 'documento_identificacao', 'data_nascimento'),
                          T_LISTA('Teste', 'teste.a10@email.pt', 'CC00000010', '2000-02-31'), v_id);
        DBMS_OUTPUT.PUT_LINE('A10 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A10 [OK]    Data invalida -> ' || SQLERRM);
    END;

    -- A11: FK aponta para um registo que não existe
    BEGIN
        SP_TABELA_INSERIR('AVIAO', T_LISTA('matricula', 'id_tipo_aviao'), T_LISTA('CS-XXX', '999'), v_id);
        DBMS_OUTPUT.PUT_LINE('A11 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A11 [OK]    FK inexistente -> ' || SQLERRM);
    END;

    -- A12: CHECK - código de aeroporto em minúsculas
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidade', 'pais'),
                          T_LISTA('xyz', 'Teste', 'Teste', 'Teste'), v_id);
        DBMS_OUTPUT.PUT_LINE('A12 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A12 [OK]    CHECK codigo maiusculas -> ' || SQLERRM);
    END;

    -- A13: CHECK - rota com origem igual ao destino
    BEGIN
        SP_TABELA_INSERIR('ROTA', T_LISTA('id_aeroporto_origem', 'id_aeroporto_destino', 'distancia_km'),
                          T_LISTA('1', '1', '100'), v_id);
        DBMS_OUTPUT.PUT_LINE('A13 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A13 [OK]    CHECK origem <> destino -> ' || SQLERRM);
    END;

    -- A14: UNIQUE - código de aeroporto repetido
    BEGIN
        SP_TABELA_INSERIR('AEROPORTO', T_LISTA('codigo', 'nome', 'cidade', 'pais'),
                          T_LISTA('FAO', 'Outro Faro', 'Faro', 'Portugal'), v_id);
        DBMS_OUTPUT.PUT_LINE('A14 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A14 [OK]    UNIQUE codigo -> ' || SQLERRM);
    END;

    -- A15: UPDATE válido
    BEGIN
        SP_TABELA_ATUALIZAR('AEROPORTO', T_LISTA('id_aeroporto', 'nome'),
                            T_LISTA(TO_CHAR(v_id_svq), 'Aeropuerto de Sevilla-San Pablo'));
        DBMS_OUTPUT.PUT_LINE('A15 [OK]    UPDATE valido: nome do aeroporto ' || v_id_svq || ' alterado');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A15 [FALHA] ' || SQLERRM);
    END;

    -- A16: UPDATE de um registo que não existe
    BEGIN
        SP_TABELA_ATUALIZAR('AEROPORTO', T_LISTA('id_aeroporto', 'nome'), T_LISTA('99999', 'Teste'));
        DBMS_OUTPUT.PUT_LINE('A16 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A16 [OK]    PK inexistente -> ' || SQLERRM);
    END;

    -- A17: UPDATE sem indicar a PK
    BEGIN
        SP_TABELA_ATUALIZAR('AEROPORTO', T_LISTA('nome'), T_LISTA('Teste'));
        DBMS_OUTPUT.PUT_LINE('A17 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A17 [OK]    PK em falta -> ' || SQLERRM);
    END;

    -- A18: UPDATE que viola um CHECK (estado do avião)
    BEGIN
        SP_TABELA_ATUALIZAR('AVIAO', T_LISTA('id_aviao', 'estado'), T_LISTA('1', 'VOANDO'));
        DBMS_OUTPUT.PUT_LINE('A18 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A18 [OK]    CHECK estado do aviao -> ' || SQLERRM);
    END;

    -- A19: UPDATE que viola um UNIQUE (matrícula de outro avião)
    BEGIN
        SP_TABELA_ATUALIZAR('AVIAO', T_LISTA('id_aviao', 'matricula'), T_LISTA('2', 'CS-TNA'));
        DBMS_OUTPUT.PUT_LINE('A19 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A19 [OK]    UNIQUE matricula -> ' || SQLERRM);
    END;

    -- A20: UPDATE que viola uma FK
    BEGIN
        SP_TABELA_ATUALIZAR('AVIAO', T_LISTA('id_aviao', 'id_tipo_aviao'), T_LISTA('2', '999'));
        DBMS_OUTPUT.PUT_LINE('A20 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A20 [OK]    FK inexistente no UPDATE -> ' || SQLERRM);
    END;

    -- A21: DELETE de um registo com dependentes (FAO tem rotas)
    BEGIN
        SP_TABELA_REMOVER('AEROPORTO', T_LISTA('id_aeroporto'), T_LISTA('1'));
        DBMS_OUTPUT.PUT_LINE('A21 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A21 [OK]    Registo com dependentes -> ' || SQLERRM);
    END;

    -- A22: DELETE de um registo que não existe
    BEGIN
        SP_TABELA_REMOVER('AEROPORTO', T_LISTA('id_aeroporto'), T_LISTA('99999'));
        DBMS_OUTPUT.PUT_LINE('A22 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A22 [OK]    PK inexistente -> ' || SQLERRM);
    END;

    -- A23: DELETE válido
    BEGIN
        SP_TABELA_REMOVER('AEROPORTO', T_LISTA('id_aeroporto'), T_LISTA(TO_CHAR(v_id_svq)));
        DBMS_OUTPUT.PUT_LINE('A23 [OK]    DELETE valido: aeroporto ' || v_id_svq || ' removido');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A23 [FALHA] ' || SQLERRM);
    END;

    -- A24: PK composta (tabela associativa) - INSERT e DELETE
    BEGIN
        SP_TABELA_INSERIR('UTILIZADOR_PERFIL', T_LISTA('id_utilizador', 'id_perfil'), T_LISTA('8', '2'), v_id);
        SP_TABELA_REMOVER('UTILIZADOR_PERFIL', T_LISTA('id_utilizador', 'id_perfil'), T_LISTA('8', '2'));
        DBMS_OUTPUT.PUT_LINE('A24 [OK]    PK composta: perfil OPERADOR dado e retirado ao utilizador 8');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A24 [FALHA] ' || SQLERRM);
    END;

    -- A25: PK composta repetida
    BEGIN
        SP_TABELA_INSERIR('UTILIZADOR_PERFIL', T_LISTA('id_utilizador', 'id_perfil'), T_LISTA('1', '1'), v_id);
        DBMS_OUTPUT.PUT_LINE('A25 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('A25 [OK]    PK composta duplicada -> ' || SQLERRM);
    END;
END;
/
