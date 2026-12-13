-- 13 - Carregamento de dados (1/2): limpar, external tables e INSERT direto
-- antes: copiar os CSV para o servidor da base de dados.
SET SERVEROUTPUT ON

-- Limpar os dados (das tabelas filhas para as tabelas pai)
PROMPT >>> 0. Limpar dados anteriores
DELETE FROM PAGAMENTO;
DELETE FROM BILHETE;
DELETE FROM RESERVA;
DELETE FROM VOO;
DELETE FROM ROTA;
DELETE FROM AVIAO;
DELETE FROM TIPO_AVIAO;
DELETE FROM PASSAGEIRO;
DELETE FROM AEROPORTO;
DELETE FROM EVENTO_SISTEMA;
DELETE FROM UTILIZADOR_PERFIL;
DELETE FROM PERFIL_PERMISSAO;
DELETE FROM UTILIZADOR;
DELETE FROM PERFIL;
DELETE FROM PERMISSAO;
DELETE FROM LOG_ERRO;
-- Fase 3: historico do expurgo e auditoria (no fim, para apagar tambem os
-- registos de auditoria criados pelos DELETE acima)
DELETE FROM EVENTO_SISTEMA_HIST;
DELETE FROM AUDITORIA;
COMMIT;

-- PARTE 1 - EXTERNAL TABLES
-- Listas maiores que vêm de fontes externas (ficheiros CSV). O Oracle lê o
-- ficheiro diretamente, sem ser preciso escrever um INSERT por linha.
PROMPT >>> PARTE 1. External tables (AEROPORTO e PASSAGEIRO)

CREATE OR REPLACE DIRECTORY DIR_ALGARSKY_CSV AS '/opt/oracle/algarsky_csv';

-- Apagar as external tables se já existirem (para poder repetir o script)
DECLARE
    TYPE t_tab_list IS TABLE OF VARCHAR2(50);
    v_tables t_tab_list := t_tab_list('EXT_AEROPORTO', 'EXT_PASSAGEIRO');
BEGIN
    FOR i IN 1 .. v_tables.COUNT LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP TABLE ' || v_tables(i);
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE != -942 THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/

-- aeroportos.csv  ->  id_aeroporto;codigo;nome;cidade;pais
CREATE TABLE EXT_AEROPORTO (
    id_aeroporto    NUMBER,
    codigo          VARCHAR2(3),
    nome            VARCHAR2(120),
    cidade          VARCHAR2(80),
    pais            VARCHAR2(80)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY DIR_ALGARSKY_CSV
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY NEWLINE
        SKIP 1
        FIELDS TERMINATED BY ';'
        MISSING FIELD VALUES ARE NULL
    )
    LOCATION ('aeroportos.csv')
)
REJECT LIMIT UNLIMITED;

-- passageiros.csv  ->  nome;email;documento_identificacao;data_nascimento
CREATE TABLE EXT_PASSAGEIRO (
    nome                    VARCHAR2(120),
    email                   VARCHAR2(150),
    documento_identificacao VARCHAR2(30),
    data_nascimento         VARCHAR2(10)
)
ORGANIZATION EXTERNAL (
    TYPE ORACLE_LOADER
    DEFAULT DIRECTORY DIR_ALGARSKY_CSV
    ACCESS PARAMETERS (
        RECORDS DELIMITED BY NEWLINE
        SKIP 1
        FIELDS TERMINATED BY ';'
        MISSING FIELD VALUES ARE NULL
    )
    LOCATION ('passageiros.csv')
)
REJECT LIMIT UNLIMITED;

-- Copiar das external tables para as tabelas da aplicação
INSERT INTO AEROPORTO (id_aeroporto, codigo, nome, cidade, pais)
SELECT id_aeroporto, UPPER(codigo), nome, cidade, pais
FROM EXT_AEROPORTO;

INSERT INTO PASSAGEIRO (nome, email, documento_identificacao, data_nascimento)
SELECT nome, LOWER(email), UPPER(documento_identificacao), TO_DATE(data_nascimento, 'YYYY-MM-DD')
FROM EXT_PASSAGEIRO;

COMMIT;

-- PARTE 2 - INSERT DIRETO
-- Dados de catálogo e configuração: poucos registos, fixos e conhecidos.
-- Os ids são indicados à mão para que as FK sejam fáceis de ler.
PROMPT >>> PARTE 2. Insert direto (perfis, permissoes, utilizadores, avioes e rotas)

-- Perfis (RF11: pelo menos 3 tipos de utilizador)
INSERT INTO PERFIL (id_perfil, nome, descricao) VALUES (1, 'ADMIN',      'Administrador do sistema');
INSERT INTO PERFIL (id_perfil, nome, descricao) VALUES (2, 'OPERADOR',   'Gestao de voos, passageiros e reservas');
INSERT INTO PERFIL (id_perfil, nome, descricao) VALUES (3, 'PASSAGEIRO', 'Cliente com acesso as suas reservas');

-- Permissões
INSERT INTO PERMISSAO (id_permissao, codigo, descricao) VALUES (1, 'GERIR_VOOS',        'Criar rotas, agendar voos e alterar o seu estado');
INSERT INTO PERMISSAO (id_permissao, codigo, descricao) VALUES (2, 'GERIR_RESERVAS',    'Criar e cancelar reservas, emitir bilhetes e registar pagamentos');
INSERT INTO PERMISSAO (id_permissao, codigo, descricao) VALUES (3, 'GERIR_PASSAGEIROS', 'Registar e alterar passageiros');
INSERT INTO PERMISSAO (id_permissao, codigo, descricao) VALUES (4, 'GERIR_OUTROS_PASSAGEIROS', 'Atuar sobre qualquer passageiro (sem ela, so sobre o proprio)');
INSERT INTO PERMISSAO (id_permissao, codigo, descricao) VALUES (5, 'GERIR_UTILIZADORES', 'Criar contas de ADMIN e OPERADOR');

-- Permissões de cada perfil
-- ADMIN e OPERADOR trabalham ao balcão (qualquer passageiro); o PASSAGEIRO
-- (cliente) só gere os seus dados e as suas reservas. Só o ADMIN cria contas
-- de funcionários.
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (1, 1);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (1, 2);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (1, 3);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (1, 4);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (1, 5);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (2, 1);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (2, 2);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (2, 3);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (2, 4);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (3, 2);
INSERT INTO PERFIL_PERMISSAO (id_perfil, id_permissao) VALUES (3, 3);

-- Utilizadores (só se guarda o hash da palavra-passe)
-- Palavras-passe: admin = Admin#2026 ; operadores = Operador#2026 ; clientes = Cliente#2026
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (1, 'admin@algarsky.pt',     FN_HASH_PASSWORD('Admin#2026'),    'S');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (2, 'operador1@algarsky.pt', FN_HASH_PASSWORD('Operador#2026'), 'S');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (3, 'operador2@algarsky.pt', FN_HASH_PASSWORD('Operador#2026'), 'S');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (4, 'ana.costa@email.pt',    FN_HASH_PASSWORD('Cliente#2026'),  'S');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (5, 'bruno.lopes@email.pt',  FN_HASH_PASSWORD('Cliente#2026'),  'S');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (6, 'carla.mendes@email.pt', FN_HASH_PASSWORD('Cliente#2026'),  'S');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (7, 'diogo.santos@email.pt', FN_HASH_PASSWORD('Cliente#2026'),  'N');
INSERT INTO UTILIZADOR (id_utilizador, email, password_hash, ativo) VALUES (8, 'eva.nunes@email.pt',    FN_HASH_PASSWORD('Cliente#2026'),  'S');

INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (1, 1);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (2, 2);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (3, 2);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (4, 3);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (5, 3);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (6, 3);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (7, 3);
INSERT INTO UTILIZADOR_PERFIL (id_utilizador, id_perfil) VALUES (8, 3);

-- Passageiro de cada cliente: tem o mesmo email da conta, e é assim que a
-- camada 2 sabe quais são as reservas de cada cliente.
INSERT INTO PASSAGEIRO (nome, email, documento_identificacao, data_nascimento) VALUES ('Ana Costa',    'ana.costa@email.pt',    'CC50000001', DATE '1992-03-14');
INSERT INTO PASSAGEIRO (nome, email, documento_identificacao, data_nascimento) VALUES ('Bruno Lopes',  'bruno.lopes@email.pt',  'CC50000002', DATE '1988-07-02');
INSERT INTO PASSAGEIRO (nome, email, documento_identificacao, data_nascimento) VALUES ('Carla Mendes', 'carla.mendes@email.pt', 'CC50000003', DATE '1995-11-23');
INSERT INTO PASSAGEIRO (nome, email, documento_identificacao, data_nascimento) VALUES ('Diogo Santos', 'diogo.santos@email.pt', 'CC50000004', DATE '1979-05-30');
INSERT INTO PASSAGEIRO (nome, email, documento_identificacao, data_nascimento) VALUES ('Eva Nunes',    'eva.nunes@email.pt',    'CC50000005', DATE '2001-01-09');

-- Tipos de avião
INSERT INTO TIPO_AVIAO (id_tipo_aviao, designacao, fabricante, capacidade_maxima) VALUES (1, 'Airbus A320',     'Airbus',  180);
INSERT INTO TIPO_AVIAO (id_tipo_aviao, designacao, fabricante, capacidade_maxima) VALUES (2, 'Airbus A321neo',  'Airbus',  220);
INSERT INTO TIPO_AVIAO (id_tipo_aviao, designacao, fabricante, capacidade_maxima) VALUES (3, 'Airbus A319',     'Airbus',  144);
INSERT INTO TIPO_AVIAO (id_tipo_aviao, designacao, fabricante, capacidade_maxima) VALUES (4, 'Embraer E195',    'Embraer', 118);
INSERT INTO TIPO_AVIAO (id_tipo_aviao, designacao, fabricante, capacidade_maxima) VALUES (5, 'ATR 72-600',      'ATR',      70);
INSERT INTO TIPO_AVIAO (id_tipo_aviao, designacao, fabricante, capacidade_maxima) VALUES (6, 'Boeing 737-800',  'Boeing',  189);

-- Aviões (10 ativos, 1 em manutenção e 1 inativo)
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (1,  'CS-TNA', 1, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (2,  'CS-TNB', 1, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (3,  'CS-TNC', 2, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (4,  'CS-TND', 2, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (5,  'CS-TNE', 3, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (6,  'CS-TNF', 4, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (7,  'CS-TNG', 4, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (8,  'CS-TNH', 5, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (9,  'CS-TNI', 5, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (10, 'CS-TNJ', 6, 'ATIVO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (11, 'CS-TNK', 1, 'MANUTENCAO');
INSERT INTO AVIAO (id_aviao, matricula, id_tipo_aviao, estado) VALUES (12, 'CS-TNL', 3, 'INATIVO');

-- Rotas (os ids dos aeroportos vêm do ficheiro aeroportos.csv)
--  1 FAO  2 LIS  3 OPO  4 FNC  5 PDL  6 TER  7 MAD  8 BCN
--  9 CDG 10 LHR 11 AMS 12 FRA 13 FCO 14 DUB 15 BRU 16 GVA
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (1,  1,  2,  216.50);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (2,  2,  1,  216.50);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (3,  2,  3,  274.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (4,  3,  2,  274.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (5,  1,  3,  448.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (6,  3,  1,  448.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (7,  2,  4,  973.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (8,  4,  2,  973.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (9,  2,  5, 1449.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (10, 5,  2, 1449.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (11, 5,  6,  170.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (12, 2,  7,  512.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (13, 7,  2,  512.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (14, 2,  8, 1003.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (15, 2,  9, 1478.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (16, 9,  2, 1478.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (17, 1, 10, 1730.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (18, 10, 1, 1730.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (19, 3,  9, 1220.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (20, 1, 11, 2010.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (21, 2, 12, 1890.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (22, 2, 13, 1863.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (23, 1, 14, 1780.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (24, 3, 15, 1460.00);
INSERT INTO ROTA (id_rota, id_aeroporto_origem, id_aeroporto_destino, distancia_km) VALUES (25, 2, 16, 1520.00);

COMMIT;

-- Ressincronizar as identity com os ids inseridos à mão. Sem isto, o próximo
-- registo criado pela aplicação tentava usar um id já ocupado.
ALTER TABLE PERFIL         MODIFY (id_perfil     GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
ALTER TABLE PERMISSAO      MODIFY (id_permissao  GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
ALTER TABLE UTILIZADOR     MODIFY (id_utilizador GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
ALTER TABLE AEROPORTO      MODIFY (id_aeroporto  GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
ALTER TABLE TIPO_AVIAO     MODIFY (id_tipo_aviao GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
ALTER TABLE AVIAO          MODIFY (id_aviao      GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
ALTER TABLE ROTA           MODIFY (id_rota       GENERATED BY DEFAULT AS IDENTITY (START WITH LIMIT VALUE));
