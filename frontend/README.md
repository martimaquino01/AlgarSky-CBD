# AlgarSky – frontend (Flask)

Interface web simples para a base de dados AlgarSky.

**Regra principal: o frontend não valida nada.** Cada formulário chama um procedimento da
camada 2 (scripts 09 a 12). Se a operação não for permitida, a base de dados recusa-a com
`RAISE_APPLICATION_ERROR` e o frontend mostra essa mensagem. Os formulários têm `novalidate`
e nenhum campo tem `required`, `min`, `max` ou `pattern`. Os campos vazios são enviados como
`NULL`, e é a base de dados que diz se são obrigatórios.

O Python só faz três coisas:
1. converte o texto dos formulários para os tipos dos parâmetros (NUMBER e DATE);
2. chama o procedimento e faz `COMMIT`, ou `ROLLBACK` se der erro, porque os procedimentos
   não fazem `COMMIT`;
3. faz `SELECT`s para mostrar os dados nas páginas.

Esconder um menu ou um formulário a quem não tem a permissão é só navegação. A permissão é
sempre verificada outra vez por `SP_VALIDAR_PERMISSAO` e `SP_VALIDAR_ACESSO_PASSAGEIRO`.

## Ficheiros

| Ficheiro | O que faz |
|---|---|
| `bd.py` | Ligação ao Oracle, transação (COMMIT/ROLLBACK), `chamar()` para os procedimentos e `consultar()` para os SELECT |
| `app.py` | Rotas Flask: uma rota por página e uma por formulário |
| `templates/` | Páginas HTML (Jinja); `_bd.html` é o indicador da ligação |
| `static/style.css` | Estilo |

| Página | Procedimentos chamados |
|---|---|
| Entrar | `SP_AUTENTICAR_UTILIZADOR` |
| Criar conta (cliente) | `SP_REGISTAR_UTILIZADOR` + `SP_REGISTAR_PASSAGEIRO`, na mesma transação |
| Reservar voo | De / Para / Data, voos encontrados e mapa de lugares; confirmar chama `SP_CRIAR_RESERVA` + `SP_EMITIR_BILHETE` na mesma transação |
| Voos | `SP_AGENDAR_VOO`, `SP_ALTERAR_ESTADO_VOO`, `SP_CRIAR_ROTA`, `FN_TAXA_OCUPACAO` |
| Passageiros | `SP_REGISTAR_PASSAGEIRO` |
| Reservas | `SP_CRIAR_RESERVA`, `SP_EMITIR_BILHETE`, `SP_REGISTAR_PAGAMENTO`, `SP_CANCELAR_RESERVA` |
| Utilizadores (ADMIN) | `SP_REGISTAR_UTILIZADOR` com `p_id_criador` |
| Relatórios | só consultas (RR01 a RR06) e, na Fase 3, as views `V_OCUPACAO_VOOS` e `V_ALERTA_QUEBRA_PROCURA` e a tabela `AUDITORIA` |

## Como executar

1. Executar os scripts da pasta `sql/` na base de dados: 01 a 14 e 17 a 20 (o 15, o 16 e o 21
   terminam com ROLLBACK e não deixam dados).
2. Instalar as dependências:
   ```
   py -m pip install -r requirements.txt
   ```
3. Indicar a ligação à base de dados (PowerShell):
   ```
   $env:ALGARSKY_USER = "BSCBD"
   $env:ALGARSKY_PASSWORD = "a_palavra_passe"
   $env:ALGARSKY_DSN = "localhost:1521/FREEPDB1"
   ```
4. Arrancar e abrir http://127.0.0.1:5000
   ```
   py app.py
   ```

O login e o menu lateral mostram se a base de dados está ligada: ponto verde para "Base de dados
ligada" e ponto vermelho para "sem ligação". Se aparecer "sem ligação", confirmem as variáveis do
passo 3 e se o Oracle está a correr.

## Contas de teste (script 13)

| Email | Palavra-passe | Perfil |
|---|---|---|
| admin@algarsky.pt | Admin#2026 | ADMIN |
| operador1@algarsky.pt | Operador#2026 | OPERADOR |
| ana.costa@email.pt | Cliente#2026 | PASSAGEIRO |
| diogo.santos@email.pt | Cliente#2026 | PASSAGEIRO (conta inativa) |

Para ver as regras da base de dados a funcionar, entre como `ana.costa@email.pt` e tente:
- abrir ou cancelar a reserva de outro passageiro;
- registar um passageiro com outro email.

Entre como operador e tente:
- passar um voo a "Em curso" com uma hora no futuro;
- emitir um bilhete para um lugar ocupado.
