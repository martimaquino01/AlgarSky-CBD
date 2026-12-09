-- 16 - Testes da camada 2, consultas de verificacao e ROLLBACK
SET SERVEROUTPUT ON SIZE UNLIMITED

PROMPT >>> B. TESTES DA CAMADA 2 (procedimentos da aplicacao)

DECLARE
    c_admin       CONSTANT NUMBER := 1;
    c_operador    CONSTANT NUMBER := 2;
    c_cliente     CONSTANT NUMBER := 4;    -- ana.costa@email.pt (perfil PASSAGEIRO)
    c_inativo     CONSTANT NUMBER := 7;
    v_id          NUMBER;
    v_id_user     NUMBER;
    v_id_pass     NUMBER;
    v_id_pass2    NUMBER;
    v_id_pass_ana NUMBER;
    v_id_rota     NUMBER;
    v_id_voo      NUMBER;
    v_id_voo2     NUMBER;
    v_id_reserva  NUMBER;
    v_id_reserva2 NUMBER;
    v_id_reserva3 NUMBER;
    v_estado      VARCHAR2(20);
    -- O voo dos testes parte daqui a 10 minutos, para se poder testar a partida
    -- e a chegada com horas reais que ja passaram. Usa o aviao CS-TNJ, que o
    -- gerador de voos (script 14) nunca usa, por isso nao ha sobreposicoes.
    v_partida     DATE := SYSDATE + 10 / 1440;
    v_partida2    DATE := TRUNC(SYSDATE) + 3 + 10 / 24;     -- daqui a 3 dias, as 10:00
BEGIN
    -- utilizadores
    BEGIN
        SP_REGISTAR_UTILIZADOR('Teste.Fase2@AlgarSky.pt', 'Segura#123', 'PASSAGEIRO', v_id_user);
        DBMS_OUTPUT.PUT_LINE('B01 [OK]    Utilizador registado com id ' || v_id_user);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B01 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_UTILIZADOR('teste.algarsky.pt', 'Segura#123', 'PASSAGEIRO', v_id);
        DBMS_OUTPUT.PUT_LINE('B02 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B02 [OK]    Email invalido -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_UTILIZADOR('curta@algarsky.pt', '123', 'PASSAGEIRO', v_id);
        DBMS_OUTPUT.PUT_LINE('B03 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B03 [OK]    Palavra-passe curta -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_UTILIZADOR('ADMIN@algarsky.pt', 'Segura#123', 'PASSAGEIRO', v_id);
        DBMS_OUTPUT.PUT_LINE('B04 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B04 [OK]    Email duplicado (traducao do erro) -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_UTILIZADOR('novo.perfil@algarsky.pt', 'Segura#123', 'PILOTO', v_id, c_admin);
        DBMS_OUTPUT.PUT_LINE('B05 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B05 [OK]    Perfil inexistente -> ' || SQLERRM);
    END;

    BEGIN
        SP_AUTENTICAR_UTILIZADOR('teste.fase2@algarsky.pt', 'Segura#123', v_id);
        DBMS_OUTPUT.PUT_LINE('B06 [OK]    Login valido do utilizador ' || v_id);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B06 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_AUTENTICAR_UTILIZADOR('teste.fase2@algarsky.pt', 'Errada#123', v_id);
        DBMS_OUTPUT.PUT_LINE('B07 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B07 [OK]    Palavra-passe errada -> ' || SQLERRM);
    END;

    BEGIN
        SP_AUTENTICAR_UTILIZADOR('diogo.santos@email.pt', 'Cliente#2026', v_id);
        DBMS_OUTPUT.PUT_LINE('B08 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B08 [OK]    Conta inativa -> ' || SQLERRM);
    END;

    -- passageiros
    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_admin, 'Maria Teste Fase2', 'maria.fase2@email.pt', 'cc99990001',
                               DATE '1995-06-15', v_id_pass);
        DBMS_OUTPUT.PUT_LINE('B09 [OK]    Passageiro registado com id ' || v_id_pass);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B09 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_admin, 'Outra Maria', 'MARIA.FASE2@email.pt', 'CC99990002',
                               DATE '1990-01-01', v_id);
        DBMS_OUTPUT.PUT_LINE('B10 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B10 [OK]    Email repetido (maiusculas) -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_admin, 'Bebe do Futuro', 'futuro@email.pt', 'CC99990003',
                               SYSDATE + 30, v_id);
        DBMS_OUTPUT.PUT_LINE('B11 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B11 [OK]    Data de nascimento no futuro -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_inativo, 'Teste Inativo', 'inativo.teste@email.pt', 'CC99990004',
                               DATE '1990-01-01', v_id);
        DBMS_OUTPUT.PUT_LINE('B12 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B12 [OK]    Utilizador inativo -> ' || SQLERRM);
    END;

    -- rotas
    BEGIN
        SP_CRIAR_ROTA(c_operador, 'FAO', 'MAD', 470, v_id_rota);
        DBMS_OUTPUT.PUT_LINE('B13 [OK]    Rota FAO -> MAD criada com id ' || v_id_rota);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B13 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_CRIAR_ROTA(c_operador, 'fao', 'mad', 470, v_id);
        DBMS_OUTPUT.PUT_LINE('B14 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B14 [OK]    Rota repetida -> ' || SQLERRM);
    END;

    BEGIN
        SP_CRIAR_ROTA(c_operador, 'LIS', 'XYZ', 500, v_id);
        DBMS_OUTPUT.PUT_LINE('B15 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B15 [OK]    Aeroporto inexistente -> ' || SQLERRM);
    END;

    BEGIN
        SP_CRIAR_ROTA(c_cliente, 'LIS', 'AMS', 1860, v_id);
        DBMS_OUTPUT.PUT_LINE('B16 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B16 [OK]    Sem permissao (cliente) -> ' || SQLERRM);
    END;

    -- voos
    BEGIN
        SP_AGENDAR_VOO(c_operador, v_id_rota, 'CS-TNJ', v_partida, v_partida + 1.5 / 24, v_id_voo);
        DBMS_OUTPUT.PUT_LINE('B17 [OK]    Voo agendado com id ' || v_id_voo);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B17 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_AGENDAR_VOO(c_operador, v_id_rota, 'CS-TNB', SYSDATE - 1, SYSDATE - 1 + 1.5 / 24, v_id);
        DBMS_OUTPUT.PUT_LINE('B18 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B18 [OK]    Partida no passado -> ' || SQLERRM);
    END;

    BEGIN
        SP_AGENDAR_VOO(c_operador, v_id_rota, 'CS-TNK', v_partida, v_partida + 1.5 / 24, v_id);
        DBMS_OUTPUT.PUT_LINE('B19 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B19 [OK]    Aviao em manutencao -> ' || SQLERRM);
    END;

    BEGIN
        SP_AGENDAR_VOO(c_operador, v_id_rota, 'CS-TNJ', v_partida + 1 / 24, v_partida + 3 / 24, v_id);
        DBMS_OUTPUT.PUT_LINE('B20 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B20 [OK]    Aviao ocupado nesse periodo -> ' || SQLERRM);
    END;

    BEGIN
        SP_AGENDAR_VOO(c_operador, v_id_rota, 'CS-TNB', v_partida, v_partida - 1 / 24, v_id);
        DBMS_OUTPUT.PUT_LINE('B21 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B21 [OK]    Chegada antes da partida -> ' || SQLERRM);
    END;

    -- reservas e bilhetes
    BEGIN
        SP_CRIAR_RESERVA(c_operador, v_id_pass, v_id_reserva);
        DBMS_OUTPUT.PUT_LINE('B22 [OK]    Reserva criada com id ' || v_id_reserva);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B22 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_CRIAR_RESERVA(c_operador, 999999, v_id);
        DBMS_OUTPUT.PUT_LINE('B23 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B23 [OK]    Passageiro inexistente -> ' || SQLERRM);
    END;

    BEGIN
        SP_EMITIR_BILHETE(c_operador, v_id_reserva, v_id_voo, '12A', 89.90, v_id);
        DBMS_OUTPUT.PUT_LINE('B24 [OK]    Bilhete emitido com id ' || v_id || ' (lugar 12A)');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B24 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_EMITIR_BILHETE(c_operador, v_id_reserva, v_id_voo, '12B', 89.90, v_id);
        DBMS_OUTPUT.PUT_LINE('B25 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B25 [OK]    Passageiro repetido no voo -> ' || SQLERRM);
    END;

    -- segunda reserva, para outro passageiro (o primeiro dos que vieram do CSV)
    SELECT MIN(id_passageiro) INTO v_id_pass2 FROM PASSAGEIRO WHERE id_passageiro <> v_id_pass;
    SP_CRIAR_RESERVA(c_operador, v_id_pass2, v_id_reserva2);

    BEGIN
        SP_EMITIR_BILHETE(c_operador, v_id_reserva2, v_id_voo, '12A', 89.90, v_id);
        DBMS_OUTPUT.PUT_LINE('B26 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B26 [OK]    Lugar ocupado -> ' || SQLERRM);
    END;

    BEGIN
        SP_EMITIR_BILHETE(c_operador, v_id_reserva2, v_id_voo, '45Z', 89.90, v_id);
        DBMS_OUTPUT.PUT_LINE('B27 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B27 [OK]    Lugar invalido -> ' || SQLERRM);
    END;

    BEGIN
        SP_EMITIR_BILHETE(c_operador, v_id_reserva2, v_id_voo, '12B', 75.00, v_id);
        DBMS_OUTPUT.PUT_LINE('B28 [OK]    Bilhete emitido com id ' || v_id || ' (lugar 12B, reserva ' || v_id_reserva2 || ')');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B28 [FALHA] ' || SQLERRM);
    END;

    -- pagamentos
    BEGIN
        SP_REGISTAR_PAGAMENTO(c_operador, v_id_reserva, 50, 'BITCOIN', v_id);
        DBMS_OUTPUT.PUT_LINE('B29 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B29 [OK]    Metodo invalido -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PAGAMENTO(c_operador, v_id_reserva, 500, 'MBWAY', v_id);
        DBMS_OUTPUT.PUT_LINE('B30 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B30 [OK]    Valor acima do montante em falta -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PAGAMENTO(c_operador, v_id_reserva, 50, 'MBWAY', v_id);
        SELECT estado INTO v_estado FROM RESERVA WHERE id_reserva = v_id_reserva;
        DBMS_OUTPUT.PUT_LINE('B31 [OK]    Pagamento parcial de 50.00; reserva continua ' || v_estado);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B31 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PAGAMENTO(c_operador, v_id_reserva, 39.90, 'CARTAO_CREDITO', v_id);
        SELECT estado INTO v_estado FROM RESERVA WHERE id_reserva = v_id_reserva;
        DBMS_OUTPUT.PUT_LINE('B32 [OK]    Pagamento final de 39.90; reserva passou a ' || v_estado);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B32 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_EMITIR_BILHETE(c_operador, v_id_reserva, v_id_voo, '20C', 89.90, v_id);
        DBMS_OUTPUT.PUT_LINE('B33 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B33 [OK]    Bilhete em reserva ja confirmada -> ' || SQLERRM);
    END;

    -- cancelamento
    BEGIN
        SP_CANCELAR_RESERVA(c_operador, v_id_reserva2);
        DBMS_OUTPUT.PUT_LINE('B34 [OK]    Reserva ' || v_id_reserva2 || ' cancelada (lugar 12B fica livre)');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B34 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_CANCELAR_RESERVA(c_operador, v_id_reserva2);
        DBMS_OUTPUT.PUT_LINE('B35 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B35 [OK]    Reserva ja cancelada -> ' || SQLERRM);
    END;

    -- estados do voo
    BEGIN
        SP_ALTERAR_ESTADO_VOO(c_operador, v_id_voo, 'CONCLUIDO', v_partida + 2 / 24);
        DBMS_OUTPUT.PUT_LINE('B36 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B36 [OK]    AGENDADO -> CONCLUIDO nao permitido -> ' || SQLERRM);
    END;

    BEGIN
        -- partiu ha 30 minutos (ate 1 hora antes da hora prevista e permitido) e chegou agora
        SP_ALTERAR_ESTADO_VOO(c_operador, v_id_voo, 'EM_CURSO', SYSDATE - 30 / 1440);
        SP_ALTERAR_ESTADO_VOO(c_operador, v_id_voo, 'CONCLUIDO', SYSDATE);
        SELECT estado INTO v_estado FROM BILHETE WHERE id_reserva = v_id_reserva;
        DBMS_OUTPUT.PUT_LINE('B37 [OK]    Voo AGENDADO -> EM_CURSO -> CONCLUIDO; bilhete passou a ' || v_estado);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B37 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_ALTERAR_ESTADO_VOO(c_operador, v_id_voo, 'AGENDADO');
        DBMS_OUTPUT.PUT_LINE('B38 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B38 [OK]    CONCLUIDO -> AGENDADO nao permitido -> ' || SQLERRM);
    END;

    BEGIN
        SP_CANCELAR_RESERVA(c_operador, v_id_reserva);
        DBMS_OUTPUT.PUT_LINE('B39 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B39 [OK]    Cancelar reserva de voo ja realizado -> ' || SQLERRM);
    END;

    -- ocupação
    BEGIN
        DBMS_OUTPUT.PUT_LINE('B40 [OK]    Taxa de ocupacao do voo ' || v_id_voo || ': ' || FN_TAXA_OCUPACAO(v_id_voo) || '%');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B40 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        DBMS_OUTPUT.PUT_LINE('B41 [FALHA] devia ter dado erro: ' || FN_TAXA_OCUPACAO(999999));
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B41 [OK]    Voo inexistente -> ' || SQLERRM);
    END;

    -- cliente: so pode gerir o seu proprio passageiro (o que tem o email da conta)
    SELECT id_passageiro INTO v_id_pass_ana FROM PASSAGEIRO WHERE email = 'ana.costa@email.pt';
    SP_AGENDAR_VOO(c_operador, v_id_rota, 'CS-TNI', v_partida2, v_partida2 + 1.5 / 24, v_id_voo2);

    BEGIN
        SP_CRIAR_RESERVA(c_cliente, v_id_pass, v_id);
        DBMS_OUTPUT.PUT_LINE('B42 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B42 [OK]    Cliente cria reserva para outro passageiro -> ' || SQLERRM);
    END;

    BEGIN
        SP_CRIAR_RESERVA(c_cliente, v_id_pass_ana, v_id_reserva3);
        SP_EMITIR_BILHETE(c_cliente, v_id_reserva3, v_id_voo2, '1A', 80.00, v_id);
        DBMS_OUTPUT.PUT_LINE('B43 [OK]    Cliente criou a sua reserva ' || v_id_reserva3 || ' e emitiu o bilhete ' || v_id);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B43 [FALHA] ' || SQLERRM);
    END;

    BEGIN
        SP_CANCELAR_RESERVA(c_cliente, v_id_reserva);
        DBMS_OUTPUT.PUT_LINE('B44 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B44 [OK]    Cliente cancela reserva de outro passageiro -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PAGAMENTO(c_cliente, v_id_reserva2, 10, 'MBWAY', v_id);
        DBMS_OUTPUT.PUT_LINE('B45 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B45 [OK]    Cliente paga reserva de outro passageiro -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_PASSAGEIRO(c_cliente, 'Outra Pessoa', 'outra.pessoa@email.pt', 'CC99990005',
                               DATE '1990-01-01', v_id);
        DBMS_OUTPUT.PUT_LINE('B46 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B46 [OK]    Cliente regista passageiro com outro email -> ' || SQLERRM);
    END;

    -- estado do voo: as horas reais nao podem estar no futuro
    BEGIN
        SP_ALTERAR_ESTADO_VOO(c_operador, v_id_voo2, 'EM_CURSO', SYSDATE + 1 / 24);
        DBMS_OUTPUT.PUT_LINE('B47 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B47 [OK]    EM_CURSO com hora no futuro -> ' || SQLERRM);
    END;

    BEGIN
        SP_ALTERAR_ESTADO_VOO(c_operador, v_id_voo2, 'EM_CURSO', SYSDATE);
        DBMS_OUTPUT.PUT_LINE('B48 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B48 [OK]    EM_CURSO de um voo previsto para daqui a 3 dias -> ' || SQLERRM);
    END;

    -- cancelar reserva cujo voo ja devia ter partido (simula-se, pela camada 1, que a
    -- hora do voo 2 ja passou e que ninguem lhe atualizou o estado)
    BEGIN
        SP_TABELA_ATUALIZAR('VOO',
            T_LISTA('id_voo', 'data_partida_prevista', 'data_chegada_prevista'),
            T_LISTA(TO_CHAR(v_id_voo2), TO_CHAR(SYSDATE - 3 / 24, 'YYYY-MM-DD HH24:MI:SS'),
                    TO_CHAR(SYSDATE - 1.5 / 24, 'YYYY-MM-DD HH24:MI:SS')));
        SP_CANCELAR_RESERVA(c_cliente, v_id_reserva3);
        DBMS_OUTPUT.PUT_LINE('B49 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B49 [OK]    Cancelar reserva de voo que ja passou -> ' || SQLERRM);
    END;

    -- criação de contas de funcionários (ADMIN/OPERADOR)
    BEGIN
        SP_REGISTAR_UTILIZADOR('intruso@email.pt', 'Segura#123', 'ADMIN', v_id);
        DBMS_OUTPUT.PUT_LINE('B50 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B50 [OK]    Auto-registo com perfil ADMIN -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_UTILIZADOR('intruso@email.pt', 'Segura#123', 'OPERADOR', v_id, c_operador);
        DBMS_OUTPUT.PUT_LINE('B51 [FALHA] devia ter dado erro');
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B51 [OK]    Operador cria conta OPERADOR -> ' || SQLERRM);
    END;

    BEGIN
        SP_REGISTAR_UTILIZADOR('operador3@algarsky.pt', 'Segura#123', 'OPERADOR', v_id, c_admin);
        DBMS_OUTPUT.PUT_LINE('B52 [OK]    Admin criou a conta de operador ' || v_id);
    EXCEPTION WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('B52 [FALHA] ' || SQLERRM);
    END;
END;
/

-- CONSULTAS DE VERIFICAÇÃO
PROMPT >>> C1. RR05 - voos com ocupacao igual ou superior a 90% (usa FN_TAXA_OCUPACAO)
SELECT v.id_voo,
       o.codigo || ' -> ' || d.codigo           AS rota,
       TO_CHAR(v.data_partida_prevista, 'YYYY-MM-DD HH24:MI') AS partida,
       FN_TAXA_OCUPACAO(v.id_voo)               AS ocupacao_pct
FROM VOO v
JOIN ROTA r      ON r.id_rota = v.id_rota
JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
WHERE FN_TAXA_OCUPACAO(v.id_voo) >= 90
ORDER BY ocupacao_pct DESC, v.id_voo;

PROMPT >>> C2. Eventos registados pelos testes (EVENTO_SISTEMA)
SELECT id_evento, id_utilizador, tipo_evento, descricao
FROM EVENTO_SISTEMA
WHERE descricao NOT LIKE 'Evento gerado automaticamente%'
ORDER BY id_evento;

-- Desfazer os dados criados pelos testes (o LOG_ERRO não é afetado)
ROLLBACK;

PROMPT >>> C3. Ultimos erros registados em LOG_ERRO (gravados mesmo apos o ROLLBACK)
SELECT id_log, TO_CHAR(data_erro, 'HH24:MI:SS') AS hora, origem, codigo_erro, mensagem
FROM LOG_ERRO
ORDER BY id_log DESC
FETCH FIRST 60 ROWS ONLY;