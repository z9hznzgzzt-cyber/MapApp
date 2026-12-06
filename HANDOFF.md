# Handoff — `overlane-1.11` (Interface e UX)

## Estado atual
- **Base e último commit de código antes da infra:** base `1.0.10` (`ae2c46f`), último commit de UX em `d15d9e67b1ad68b9e28a54a061424976d37ef93b` (*Estender o fundo dos Recentes por trás do teclado*).
- **No código (`overlane-1.11`):**
  - Ícone claro/escuro (`03d6968`).
  - Telas de boas-vindas e apresentação (`c974783` — `Sources/FirstLaunch.swift`, `Sources/Vou.swift`).
  - Redesign da busca e Recentes com ajuste ao teclado (`1846128`..`d15d9e6` — `Sources/MapSearchPanel.swift` e `Tests/SearchUITests`).
- **Compilado (IPA):** nenhum IPA instalável da série `1.11` foi gerado ainda. `project.yml` ainda está com `CURRENT_PROJECT_VERSION: "10"` — atualizar para o próximo número livre do projeto (previsto **15**, conferindo `HANDOFF.md` da `main` e `overlane-1.1`) antes da primeira compilação.
- **Pendente no escopo 1.11:** abertura animada, idiomas (inglês/espanhol em todo o app + decisão sobre guia de voz), redesign de Configurações, redesign de Detalhes de locais (POI), polimento visual geral e validação visual em iPhone físico.

## Próximo passo imediato
1. Confirmar a execução de `.github/workflows/test-search.yml` diretamente na branch `overlane-1.11`.
2. Avançar nas próximas frentes de UX (abertura animada, idiomas PT/EN/ES, Configurações, POI) ou gerar o primeiro IPA da `1.11` via `Build iOS IPA` (`workflow_dispatch`, após atualizar `CURRENT_PROJECT_VERSION` em `project.yml`).

## Bloqueios / atenção
- Não integrar mudanças de câmera da `overlane-1.1` antes da aprovação da build `14` (ou sucessora) em movimento no iPhone.
- Ambas as branches editam `Sources/Vou.swift`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 06/12/2026 | Antigravity | Infra CI/Handoff | Adicionados `AGENTS.md`, `HANDOFF.md`, `.github/workflows/build-ios.yml` (`workflow_dispatch`, bundle ID `app.topaz5224.elephant1433`, SHA-256) e `.github/workflows/test-search.yml` na `overlane-1.11`. | Confirmar `Validar busca do Overlane` na `overlane-1.11` e escolher a próxima entrega de UX ou gerar o primeiro IPA da `1.11`. |
