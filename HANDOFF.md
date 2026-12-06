# Handoff — `main` (Overlane Maps)

## Estado atual
- **Linha estável de referência:** `1.0.10` (build `10`, commit `ae2c46f929ae50f5fb09c0880779b5f55ca17aef`, pendente tag `v1.0.10`).
- **Última build arquivada no projeto:** `14` (`1.1.0`, commit `911719f` em `build-overlane-1.1.0-14` / registro `ef5eeba` em `overlane-1.1`).
- **Próxima build prevista no contador global:** **15** (sujeita à conferência antes de qualquer compilação; atenção: `overlane-1.11` ainda está com `CURRENT_PROJECT_VERSION: "10"`).

## Próximos passos imediatos
1. Validar o novo `.github/workflows/build-ios.yml` via `workflow_dispatch` e `.github/workflows/test-search.yml` na `overlane-1.11`.
2. Após validar os workflows:
   - Criar tag `v1.0.10` no commit `ae2c46f929ae50f5fb09c0880779b5f55ca17aef`.
   - Preservar o commit exclusivo `911719f6d67c58c01e70e2df1ef7ed0649911d2d` (`build-overlane-1.1.0-14`) com tag/referência própria.
   - Auditar commits exclusivos nas 18 branches candidatas antes de excluir qualquer uma.

## Bloqueios / decisões pendentes
- O servidor MCP do GitHub não cria tags nem apaga branches: a criação de `v1.0.10`, a tag/referência da build 14 e a limpeza das branches antigas ficam para execução via Git CLI (Codex) após validação do CI.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 06/12/2026 | Antigravity | Inicial (infra) | Adicionados `AGENTS.md`, `HANDOFF.md`, `build-ios.yml` (`workflow_dispatch`, dupla cópia de perfil, checagem de bundle ID e SHA-256) e `test-search.yml` (`workflow_dispatch`); próximo passo: alinhar `main` com `1.0.10` (`ae2c46f`). | Validar `build-ios.yml` e `test-search.yml`, depois criar tag `v1.0.10` e limpar branches antigas. |
