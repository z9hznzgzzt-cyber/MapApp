# Handoff — `main` (Overlane Maps)

## Estado atual
- **Linha estável de referência** `1.0.10` (build `10`, commit `ae2c46f929ae50f5fb09c0880779b5f55ca17aef`). Esse commit está no histórico da `main` e é o alvo confirmado da tag [`v1.0.10`](https://github.com/z9hznzgzzt-cyber/MapApp/tree/v1.0.10).
- **Última build arquivada** `14` (`1.1.0`). O commit `911719f6d67c58c01e70e2df1ef7ed0649911d2d` foi preservado em [`arquivo/build-1.1.0-14`](https://github.com/z9hznzgzzt-cyber/MapApp/tree/arquivo/build-1.1.0-14).
- **Build reservada no código (`overlane-1.1`):** `15` (`1.1.0`, commit [`d969d02`](https://github.com/z9hznzgzzt-cyber/MapApp/commit/d969d02018238b31d8885c3ccdb779a00919c668) — aguardando compilação via GitHub Actions, Codemagic ou Xcode e teste em movimento no iPhone).
- **Build compilada anterior (`overlane-1.11`):** `17` (`1.11.0`, design, commit `bf75eceedda90579e4305395e0f0be10178efe5c`, `SHA-256: 69712ec5452ddfb7e1757e5c9f34964a6e07603d73e7a081c71a1ea3b44f097d`). [Execução](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47959100330) · [IPA direto](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47959100330/artifacts/16122406974).
- **Build reservada para `overlane-1.11`:** `18` (`1.11.0`, incluindo correções de `b53ce6e`: fim do tremor no arrasto da busca/POI com `coordinateSpace: .global` e subida animada do painel POI).
- **Próxima build prevista** `19`, sujeita à conferência antes de compilar.
- A validação da infraestrutura foi informada pelo usuário. A validação da câmera da build 15 em movimento no iPhone segue pendente (o teste em campo da build 14 motivou os ajustes da build 15).

## Auditoria das 18 branches temporárias

Comparadas com `main`, `overlane-1.1` e `overlane-1.11`. Nenhum PR aberto no momento da conferência.

**6 branches removidas após confirmar a tag `v1.0.10`**

- Histórico já incorporado à `main` (`correcao-camera-navegacao` (`ae2c46f`), `navegacao-guiada` (`3ead578`)).
- Build 14 com o mesmo commit já preservado em `arquivo/build-1.1.0-14` (`build-overlane-1.1.0-14` (`911719f`)).
- Workflows pontuais substituídos pela infraestrutura atual, sem código ou casos de teste próprios (`ipa-direto-45614130808` (`6c78176`), `teste-camera-8b05593c` (`3b35341`), `verificar-camera-transito-a159c2c6` (`c9bc891`)).

**12 mantidas por conterem código, testes ou procedimentos históricos exclusivos**

- Diagnóstico e reprodução de manobras (`diagnostico-ordem-manobras` (`19e0578`), `simular-ordem-manobras` (`078b5c2`)).
- Câmera, enquadramento, foco e rotas simuladas (`codemagic-camera-1-a-5-km` (`948f38e`), `teste-enquadramento-1-1` (`0fcb57b`), `teste-navegacao-movimento-3ead5780` (`e289e66`), `teste-referencia-camera-1-0-10` (`9b893a1`), `validacao-camera-1-a-5-km` (`4a792c2`), `verificar-foco-2b09b484` (`0f48f82`), `verificar-foco-c7bfb67b` (`81f69ea`)).
- Interface, seleção no mapa e busca (`teste-interface-abb3a4c1` (`6bcd538`), `teste-selecao-8b928568` (`3b210d1`), `validacao-busca-1.11` (`2ee5b66`)).

## Próximos passos

- Confirmar o número da próxima build antes de compilar nas branches oficiais (`15` para `overlane-1.1`, `16`/`17`/`18` para `overlane-1.11`; próxima prevista: `19`).
- Compilar a build 15 na `overlane-1.1` e validar em movimento no iPhone antes de integrar a `1.1` à `1.11`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 08/12/2026 | Antigravity | `1.11` (`b53ce6e` → build `18`) | Reservada build `18` para `overlane-1.11` (correção de tremor no arrasto + entrada animada do POI; próxima livre: `19`). | Compilar IPA da build `18` via GitHub Actions e validar no iPhone. |
| 07/12/2026 | Antigravity | `1.11` (`bf75ece` → build `17`) | Compilado e verificado no GitHub Actions o IPA `Overlane-1.11.0-build-17.ipa` ([run `47959100330`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47959100330)); próxima livre: `18`. | Testar o design da build `17` no iPhone. |
| 07/12/2026 | Codex | `5bd70ca` (`1.11`) | Build 16 compilada e verificada no GitHub Actions. | Testar o design no iPhone. |
| 06/12/2026 | Antigravity | `d969d02` (`1.1`) | Aplicados ajustes de câmera e rotatória da build 15 na `overlane-1.1` e reservado número 15 no contador global (próxima livre: `16`). | Compilar build 15 (Actions, Codemagic ou Xcode) e validar em movimento no iPhone. |
| 06/12/2026 | Codex | `ae2c46f` / `911719f` | Confirmei a tag criada pelo usuário, preservei a referência da build 14 e removi as seis branches auditadas. Restam as três oficiais, a referência de arquivo e as 12 temporárias com material exclusivo. | Validar a câmera da build 14 em movimento no iPhone. |
| 06/12/2026 | Codex | `911719f` | Preservei a build 14 e concluí a auditoria das 18 branches temporárias. | Criar e conferir `v1.0.10`, depois remover as seis candidatas. |
| 06/12/2026 | Antigravity | Inicial (infra) | Adicionados `AGENTS.md`, `HANDOFF.md`, `build-ios.yml` (`workflow_dispatch`, dupla cópia de perfil, checagem de bundle ID e SHA-256) e `test-search.yml` (`workflow_dispatch`); próximo passo: alinhar `main` com `1.0.10` (`ae2c46f`). | Validar `build-ios.yml` e `test-search.yml`, depois criar tag `v1.0.10` e limpar branches antigas. |
