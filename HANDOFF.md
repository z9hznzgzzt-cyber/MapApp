# Handoff — `main` (Overlane Maps)

## Estado atual
- **Linha estável de referência** `1.0.10` (build `10`, commit `ae2c46f929ae50f5fb09c0880779b5f55ca17aef`). Esse commit está no histórico da `main` e a tag `v1.0.10` segue pendente.
- **Última build arquivada** `14` (`1.1.0`). O commit `911719f6d67c58c01e70e2df1ef7ed0649911d2d` foi preservado em [`arquivo/build-1.1.0-14`](https://github.com/z9hznzgzzt-cyber/MapApp/tree/arquivo/build-1.1.0-14).
- **Próxima build prevista** `15`, sujeita à conferência antes de compilar. A `overlane-1.11` ainda estava com `CURRENT_PROJECT_VERSION: "10"` no último registro.
- A validação da infraestrutura foi informada pelo usuário. A validação da câmera da build 14 em movimento no iPhone segue como etapa separada.

## Auditoria das 18 branches temporárias

Comparadas com `main`, `overlane-1.1` e `overlane-1.11`. Nenhum PR aberto no momento da conferência.

**6 candidatas à remoção após confirmar a tag `v1.0.10`**

- Histórico já incorporado à `main` (`correcao-camera-navegacao` (`ae2c46f`), `navegacao-guiada` (`3ead578`)).
- Build 14 com o mesmo commit já preservado em `arquivo/build-1.1.0-14` (`build-overlane-1.1.0-14` (`911719f`)).
- Workflows pontuais substituídos pela infraestrutura atual, sem código ou casos de teste próprios (`ipa-direto-45614130808` (`6c78176`), `teste-camera-8b05593c` (`3b35341`), `verificar-camera-transito-a159c2c6` (`c9bc891`)).

**12 mantidas por conterem código, testes ou procedimentos históricos exclusivos**

- Diagnóstico e reprodução de manobras (`diagnostico-ordem-manobras` (`19e0578`), `simular-ordem-manobras` (`078b5c2`)).
- Câmera, enquadramento, foco e rotas simuladas (`codemagic-camera-1-a-5-km` (`948f38e`), `teste-enquadramento-1-1` (`0fcb57b`), `teste-navegacao-movimento-3ead5780` (`e289e66`), `teste-referencia-camera-1-0-10` (`9b893a1`), `validacao-camera-1-a-5-km` (`4a792c2`), `verificar-foco-2b09b484` (`0f48f82`), `verificar-foco-c7bfb67b` (`81f69ea`)).
- Interface, seleção no mapa e busca (`teste-interface-abb3a4c1` (`6bcd538`), `teste-selecao-8b928568` (`3b210d1`), `validacao-busca-1.11` (`2ee5b66`)).

## Próximos passos e bloqueio

1. Criar `v1.0.10` no commit `ae2c46f929ae50f5fb09c0880779b5f55ca17aef`. O Git local ficou sem resolução de DNS para o GitHub e o conector não ofereceu criação de tags.
2. Conferir a tag remota e os commits das seis candidatas antes da remoção. As 18 branches auditadas continuam presentes.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 06/12/2026 | Codex | `911719f` | Preservei a build 14 e concluí a auditoria das 18 branches temporárias. | Criar e conferir `v1.0.10`, depois remover as seis candidatas. |
| 06/12/2026 | Antigravity | Inicial (infra) | Adicionados `AGENTS.md`, `HANDOFF.md`, `build-ios.yml` (`workflow_dispatch`, dupla cópia de perfil, checagem de bundle ID e SHA-256) e `test-search.yml` (`workflow_dispatch`); próximo passo: alinhar `main` com `1.0.10` (`ae2c46f`). | Validar `build-ios.yml` e `test-search.yml`, depois criar tag `v1.0.10` e limpar branches antigas. |
