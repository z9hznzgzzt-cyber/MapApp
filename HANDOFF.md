# Handoff — `overlane-1.11` (Interface e UX)

## Estado atual
- **Base e último commit de código antes da infra:** base `1.0.10` (`ae2c46f`), último commit de UX em `d15d9e67b1ad68b9e28a54a061424976d37ef93b` (*Estender o fundo dos Recentes por trás do teclado*).
- **No código (`overlane-1.11`):**
  - Ícone claro/escuro (`03d6968`).
  - Telas de boas-vindas e apresentação (`c974783` — `Sources/FirstLaunch.swift`, `Sources/Vou.swift`).
  - Redesign da busca e Recentes com ajuste ao teclado (`1846128`..`d15d9e6` — `Sources/MapSearchPanel.swift` e `Tests/SearchUITests`, workflow `Validar busca do Overlane` aprovado no run `47693853876`).
  - Redesign do painel de Detalhes de locais (POI) (`Sources/PlaceDetailPanel.swift`, `Sources/{pt-BR,en,es}.lproj/PlaceDetail.strings`, integração em `Sources/Vou.swift` e teste `testPlaceDetailPanelCompactAndExpanded` em `Tests/SearchUITests/SearchUITests.swift`): cartão Liquid Glass claro/escuro compacto e expandido por arrasto ou botão, botão **Ir** âmbar `#FFC742`, botões adaptativos **Ligar** (`#116441`) e **Site** (`#185BAA` in-app via `SFSafariViewController`), seção de distância/coordenadas/copiar endereço e ficha nativa `.mapItemDetailSheet` in-app no iOS 18+ sem sair do Overlane.
- **Compilado (IPA):** nenhum IPA instalável da série `1.11` foi gerado ainda. `project.yml` ainda está com `CURRENT_PROJECT_VERSION: "10"` — atualizar para o próximo número livre do projeto (**16**, pois a `15` está reservada na `overlane-1.1` conforme `HANDOFF.md` da `main`) antes da primeira compilação.
- **Pendente no escopo 1.11:** abertura animada, idiomas (inglês/espanhol no restante do app + decisão sobre guia de voz), redesign de Configurações, polimento visual geral e validação visual em iPhone físico (incluindo ficha POI em dispositivo real).

## Próximo passo imediato
1. Confirmar a execução automática de `.github/workflows/test-search.yml` (`Validar busca do Overlane`) na branch `overlane-1.11` após o push do painel de POI.
2. Avançar nas próximas frentes de UX (Configurações, idiomas PT/EN/ES no restante do app, abertura animada) ou gerar o primeiro IPA da `1.11` via `Build iOS IPA` (`workflow_dispatch`, reservando a build **`16`** em `main/HANDOFF.md` e atualizando `CURRENT_PROJECT_VERSION` em `project.yml`).

## Bloqueios / atenção
- Não integrar mudanças de câmera da `overlane-1.1` antes da aprovação da build `15` (sucessora da `14`) em movimento no iPhone.
- Ambas as branches editam `Sources/Vou.swift`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 06/12/2026 | Antigravity | Panel POI (`Sources/PlaceDetailPanel.swift` + wiring) | Implementado o redesign do painel de Detalhes de locais (POI) compacto/expandido, localizado em PT/EN/ES, com `SFSafariViewController` e `.mapItemDetailSheet` in-app no iOS 18+, mais teste de UI no simulador. | Confirmar CI (`Validar busca do Overlane`) na `overlane-1.11` e seguir para Configurações / idiomas / abertura animada. |
| 06/12/2026 | Antigravity | Infra CI/Handoff (`22718ab`) | Adicionados `AGENTS.md`, `HANDOFF.md`, `.github/workflows/build-ios.yml` (`workflow_dispatch`, bundle ID `app.topaz5224.elephant1433`, SHA-256) e `.github/workflows/test-search.yml` na `overlane-1.11`; `Validar busca do Overlane` passou (`47693853876`). | Avançar no redesign de POI / UX. |
