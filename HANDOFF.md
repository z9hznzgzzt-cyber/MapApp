# Handoff — `overlane-1.11` (Interface e UX)

## Estado atual
- **Base e último commit de código antes da infra:** base `1.0.10` (`ae2c46f`), último commit de UX em `d15d9e67b1ad68b9e28a54a061424976d37ef93b` (*Estender o fundo dos Recentes por trás do teclado*).
- **No código (`overlane-1.11`):**
  - Ícone claro/escuro (`03d6968`).
  - Telas de boas-vindas e apresentação (`c974783` — `Sources/FirstLaunch.swift`, `Sources/Vou.swift`).
  - Redesign da busca e Recentes com ajuste ao teclado (`1846128`..`d15d9e6` — `Sources/MapSearchPanel.swift` e `Tests/SearchUITests`, workflow `Validar busca do Overlane` aprovado no run `47693853876`).
  - Redesign do painel de Detalhes de locais (POI) (`Sources/PlaceDetailPanel.swift`, `Sources/{pt-BR,en,es}.lproj/PlaceDetail.strings`, integração em `Sources/Vou.swift` e teste `testPlaceDetailPanelCompactAndExpanded` em `Tests/SearchUITests/SearchUITests.swift`): cartão Liquid Glass claro/escuro compacto e expandido por arrasto ou botão, botão **Ir** âmbar `#FFC742`, botões adaptativos **Ligar** (`#116441`) e **Site** (`#185BAA` in-app via `SFSafariViewController`), seção de distância/coordenadas/copiar endereço e ficha nativa `.mapItemDetailSheet` in-app no iOS 18+ sem sair do Overlane.
- **Compilado (IPA):** `1.11.0 (build 16)`, commit `5bd70cac959ca8e7f1a29f27fd1a64573f6dac52`, assinada e verificada pelo GitHub Actions. [Execução](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47931322878) · [IPA direto](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47931322878/artifacts/16109289987).
- **Confirmado no iPhone:** teste de design da build 16 pendente.
- **Pendente no escopo 1.11:** abertura animada, idiomas (inglês/espanhol no restante do app + decisão sobre guia de voz), redesign de Configurações, polimento visual geral e validação visual em iPhone físico (incluindo ficha POI em dispositivo real).

## Próximo passo imediato
1. Confirmar a execução automática de `.github/workflows/test-search.yml` (`Validar busca do Overlane`) na branch `overlane-1.11` após o push do painel de POI.
2. Testar o design da build 16 no iPhone e registrar o resultado. Avançar nas frentes de UX conforme o retorno.

## Bloqueios / atenção
- Não integrar mudanças de câmera da `overlane-1.1` antes da aprovação da build `15` (sucessora da `14`) em movimento no iPhone.
- Ambas as branches editam `Sources/Vou.swift`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 07/12/2026 | Codex | `5bd70ca` | Corrigi o comando de assinatura no workflow da 1.11 e gerei o IPA validado da build 16. | Testar o design da build 16 no iPhone. |
| 06/12/2026 | Antigravity | Panel POI (`Sources/PlaceDetailPanel.swift` + wiring) | Implementado o redesign do painel de Detalhes de locais (POI) compacto/expandido, localizado em PT/EN/ES, com `SFSafariViewController` e `.mapItemDetailSheet` in-app no iOS 18+, mais teste de UI no simulador. | Confirmar CI (`Validar busca do Overlane`) na `overlane-1.11` e seguir para Configurações / idiomas / abertura animada. |
| 06/12/2026 | Antigravity | Infra CI/Handoff (`22718ab`) | Adicionados `AGENTS.md`, `HANDOFF.md`, `.github/workflows/build-ios.yml` (`workflow_dispatch`, bundle ID `app.topaz5224.elephant1433`, SHA-256) e `.github/workflows/test-search.yml` na `overlane-1.11`; `Validar busca do Overlane` passou (`47693853876`). | Avançar no redesign de POI / UX. |
