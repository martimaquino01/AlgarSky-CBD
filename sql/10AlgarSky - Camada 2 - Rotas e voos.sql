-- 10 - Camada 2: rotas e voos
-- Cria uma rota entre dois aeroportos (indicados pelo código). Permissão: GERIR_VOOS.
-- Regras: os aeroportos existem; distancia ate 20000 km.
-- "Origem diferente do destino" (CHECK ck_rota_aeroportos_distintos) e "rota nao
-- repetida" (UNIQUE uk_rota_origem_destino) ja sao constraints: a camada 1 valida-as.
CREATE OR REPLACE PROCEDURE SP_CRIAR_ROTA (
    p_id_utilizador  IN  NUMBER,
    p_codigo_origem  IN  VARCHAR2,
    p_codigo_destino IN  VARCHAR2,
    p_distancia_km   IN  NUMBER,
    p_id_rota        OUT NUMBER
) IS
    c_origem     CONSTANT VARCHAR2(30) := 'SP_CRIAR_ROTA';
    v_id_origem  NUMBER;
    v_id_destino NUMBER;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_VOOS');

    SELECT MAX(id_aeroporto) INTO v_id_origem  FROM AEROPORTO WHERE codigo = UPPER(TRIM(p_codigo_origem));
    SELECT MAX(id_aeroporto) INTO v_id_destino FROM AEROPORTO WHERE codigo = UPPER(TRIM(p_codigo_destino));

    IF v_id_origem IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O aeroporto de origem ' || p_codigo_origem || ' nao existe.');
    END IF;
    IF v_id_destino IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O aeroporto de destino ' || p_codigo_destino || ' nao existe.');
    END IF;

    IF p_distancia_km IS NULL OR p_distancia_km <= 0 OR p_distancia_km > 20000 THEN
        SP_ERRO(c_origem, -20010, 'Distancia invalida: tem de estar entre 0 e 20000 km.');
    END IF;

    SP_TABELA_INSERIR('ROTA',
        T_LISTA('id_aeroporto_origem', 'id_aeroporto_destino', 'distancia_km'),
        T_LISTA(TO_CHAR(v_id_origem), TO_CHAR(v_id_destino), TO_CHAR(p_distancia_km)),
        p_id_rota);

    SP_REGISTAR_EVENTO(p_id_utilizador, 'CRIAR_ROTA',
        'Rota ' || p_id_rota || ': ' || UPPER(p_codigo_origem) || ' -> ' || UPPER(p_codigo_destino));
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/

-- Agenda um voo numa rota com um avião (indicado pela matrícula). Permissão: GERIR_VOOS.
-- Regras: a rota existe; o avião existe e está ATIVO
CREATE OR REPLACE PROCEDURE SP_AGENDAR_VOO (
    p_id_utilizador IN  NUMBER,
    p_id_rota       IN  NUMBER,
    p_matricula     IN  VARCHAR2,
    p_partida       IN  DATE,
    p_chegada       IN  DATE,
    p_id_voo        OUT NUMBER
) IS
    c_origem     CONSTANT VARCHAR2(30) := 'SP_AGENDAR_VOO';
    v_id_aviao   NUMBER;
    v_estado     VARCHAR2(20);
    v_total      NUMBER;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_VOOS');

    SELECT COUNT(*) INTO v_total FROM ROTA WHERE id_rota = p_id_rota;
    IF v_total = 0 THEN
        SP_ERRO(c_origem, -20010, 'A rota ' || p_id_rota || ' nao existe.');
    END IF;

    SELECT MAX(id_aviao), MAX(estado) INTO v_id_aviao, v_estado
    FROM AVIAO
    WHERE matricula = UPPER(TRIM(p_matricula));
    IF v_id_aviao IS NULL THEN
        SP_ERRO(c_origem, -20010, 'Nao existe nenhum aviao com a matricula ' || p_matricula || '.');
    END IF;

    -- Bloqueia a linha do aviao ate ao fim da transacao (row lock TX). Se duas sessoes
    -- agendarem ao mesmo tempo um voo para este aviao, a segunda espera pela primeira,
    -- por isso a verificacao de sobreposicao de horarios mais abaixo e sempre correta.
    SELECT estado INTO v_estado FROM AVIAO WHERE id_aviao = v_id_aviao FOR UPDATE;

    IF v_estado <> 'ATIVO' THEN
        SP_ERRO(c_origem, -20010, 'O aviao ' || UPPER(p_matricula) || ' nao esta ativo (estado: ' || v_estado || ').');
    END IF;

    IF p_partida IS NULL OR p_partida <= SYSDATE THEN
        SP_ERRO(c_origem, -20010, 'A data de partida tem de ser no futuro.');
    END IF;
    IF p_chegada IS NULL OR p_chegada <= p_partida THEN
        SP_ERRO(c_origem, -20010, 'A chegada tem de ser depois da partida.');
    END IF;
    IF p_chegada - p_partida > 18 / 24 THEN
        SP_ERRO(c_origem, -20010, 'Um voo nao pode durar mais de 18 horas.');
    END IF;

    SELECT COUNT(*) INTO v_total
    FROM VOO
    WHERE id_aviao = v_id_aviao
      AND estado <> 'CANCELADO'
      AND data_partida_prevista < p_chegada
      AND data_chegada_prevista > p_partida;
    IF v_total > 0 THEN
        SP_ERRO(c_origem, -20010, 'O aviao ' || UPPER(p_matricula) || ' ja tem um voo marcado nesse periodo.');
    END IF;

    SP_TABELA_INSERIR('VOO',
        T_LISTA('id_rota', 'id_aviao', 'data_partida_prevista', 'data_chegada_prevista', 'estado'),
        T_LISTA(TO_CHAR(p_id_rota), TO_CHAR(v_id_aviao),
                TO_CHAR(p_partida, 'YYYY-MM-DD HH24:MI:SS'),
                TO_CHAR(p_chegada, 'YYYY-MM-DD HH24:MI:SS'), 'AGENDADO'),
        p_id_voo);

    SP_REGISTAR_EVENTO(p_id_utilizador, 'AGENDAR_VOO',
        'Voo ' || p_id_voo || ' agendado na rota ' || p_id_rota || ' com o aviao ' || UPPER(p_matricula)
        || ' para ' || TO_CHAR(p_partida, 'YYYY-MM-DD HH24:MI'));
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/

-- Muda o estado de um voo, respeitando o fluxo de estados. Permissão: GERIR_VOOS.
--     AGENDADO -> ATRASADO | EM_CURSO | CANCELADO
--     ATRASADO -> EM_CURSO | CANCELADO
--     EM_CURSO -> CONCLUIDO
--     CONCLUIDO e CANCELADO são estados finais.
-- EM_CURSO guarda a partida real; CONCLUIDO guarda a chegada real e passa os
-- bilhetes válidos a UTILIZADO; CANCELADO cancela os bilhetes válidos.
-- p_data_hora: hora real da partida/chegada (por omissão, agora). Não pode
-- estar no futuro (só se regista o que já aconteceu) e o voo não pode partir
-- mais de 1 hora antes da hora prevista.
CREATE OR REPLACE PROCEDURE SP_ALTERAR_ESTADO_VOO (
    p_id_utilizador IN NUMBER,
    p_id_voo        IN NUMBER,
    p_novo_estado   IN VARCHAR2,
    p_data_hora     IN DATE DEFAULT SYSDATE
) IS
    c_origem          CONSTANT VARCHAR2(30) := 'SP_ALTERAR_ESTADO_VOO';
    v_novo            VARCHAR2(4000) := UPPER(TRIM(p_novo_estado));
    v_atual           VARCHAR2(20);
    v_partida_prevista DATE;
    v_partida_real    DATE;
    v_permitido       BOOLEAN;
    v_bilhetes        NUMBER := 0;
BEGIN
    SAVEPOINT inicio;
    SP_VALIDAR_PERMISSAO(c_origem, p_id_utilizador, 'GERIR_VOOS');

    SELECT MAX(estado), MAX(data_partida_prevista), MAX(data_partida_real)
    INTO v_atual, v_partida_prevista, v_partida_real
    FROM VOO
    WHERE id_voo = p_id_voo;
    IF v_atual IS NULL THEN
        SP_ERRO(c_origem, -20010, 'O voo ' || p_id_voo || ' nao existe.');
    END IF;
    IF v_novo IS NULL THEN
        SP_ERRO(c_origem, -20010, 'Tem de indicar o novo estado do voo.');
    END IF;

    -- fluxo de estados permitido
    v_permitido := (v_atual = 'AGENDADO' AND v_novo IN ('ATRASADO', 'EM_CURSO', 'CANCELADO'))
                OR (v_atual = 'ATRASADO' AND v_novo IN ('EM_CURSO', 'CANCELADO'))
                OR (v_atual = 'EM_CURSO' AND v_novo = 'CONCLUIDO');
    IF NOT v_permitido THEN
        SP_ERRO(c_origem, -20010, 'Nao e permitido passar o voo ' || p_id_voo || ' de ' || v_atual || ' para ' || v_novo || '.');
    END IF;

    -- datas reais: so se regista o que ja aconteceu
    IF v_novo IN ('EM_CURSO', 'CONCLUIDO') AND (p_data_hora IS NULL OR p_data_hora > SYSDATE) THEN
        SP_ERRO(c_origem, -20010, 'A hora real de partida/chegada tem de ser indicada e nao pode estar no futuro.');
    END IF;
    IF v_novo = 'EM_CURSO' AND p_data_hora < v_partida_prevista - 1 / 24 THEN
        SP_ERRO(c_origem, -20010, 'O voo ' || p_id_voo || ' esta previsto para '
                || TO_CHAR(v_partida_prevista, 'YYYY-MM-DD HH24:MI') || ' e nao pode partir mais de 1 hora antes.');
    END IF;

    IF v_novo = 'EM_CURSO' THEN
        SP_TABELA_ATUALIZAR('VOO',
            T_LISTA('id_voo', 'estado', 'data_partida_real'),
            T_LISTA(TO_CHAR(p_id_voo), v_novo, TO_CHAR(p_data_hora, 'YYYY-MM-DD HH24:MI:SS')));

    ELSIF v_novo = 'CONCLUIDO' THEN
        IF p_data_hora <= v_partida_real THEN
            SP_ERRO(c_origem, -20010, 'A hora de chegada tem de ser posterior a partida real ('
                    || TO_CHAR(v_partida_real, 'YYYY-MM-DD HH24:MI') || ').');
        END IF;
        SP_TABELA_ATUALIZAR('VOO',
            T_LISTA('id_voo', 'estado', 'data_chegada_real'),
            T_LISTA(TO_CHAR(p_id_voo), v_novo, TO_CHAR(p_data_hora, 'YYYY-MM-DD HH24:MI:SS')));

        FOR b IN (SELECT id_bilhete FROM BILHETE WHERE id_voo = p_id_voo AND estado = 'VALIDO') LOOP
            SP_TABELA_ATUALIZAR('BILHETE', T_LISTA('id_bilhete', 'estado'),
                                T_LISTA(TO_CHAR(b.id_bilhete), 'UTILIZADO'));
            v_bilhetes := v_bilhetes + 1;
        END LOOP;

    ELSE  -- ATRASADO ou CANCELADO
        SP_TABELA_ATUALIZAR('VOO', T_LISTA('id_voo', 'estado'), T_LISTA(TO_CHAR(p_id_voo), v_novo));

        IF v_novo = 'CANCELADO' THEN
            FOR b IN (SELECT id_bilhete FROM BILHETE WHERE id_voo = p_id_voo AND estado = 'VALIDO') LOOP
                SP_TABELA_ATUALIZAR('BILHETE', T_LISTA('id_bilhete', 'estado'),
                                    T_LISTA(TO_CHAR(b.id_bilhete), 'CANCELADO'));
                v_bilhetes := v_bilhetes + 1;
            END LOOP;
        END IF;
    END IF;

    SP_REGISTAR_EVENTO(p_id_utilizador, 'ALTERAR_ESTADO_VOO',
        'Voo ' || p_id_voo || ': ' || v_atual || ' -> ' || v_novo || ' (' || v_bilhetes || ' bilhete(s) alterado(s))');
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio;
        SP_TRATAR_EXCECAO(c_origem, SQLCODE, SQLERRM);
END;
/
