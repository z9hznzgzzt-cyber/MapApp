# Handoff — `overlane-1.11` (Interface e UX)

## Estado atual
- **Base e último commit de código antes da infra:** base `1.0.10` (`ae2c46f`), último commit de UX em `d15d9e67b1ad68b9e28a54a061424976d37ef93b` (*Estender o fundo dos Recentes por trás do teclado*).
- **No código (`overlane-1.11`):**
  - Ícone claro/escuro (`03d6968`).
  - Telas de boas-vindas e apresentação (`c974783` — `Sources/FirstLaunch.swift`, `Sources/Vou.swift`).
  - Redesign da busca e Recentes com ajuste ao teclado (`1846128`..`d15d9e6` — `Sources/MapSearchPanel.swift` e `Tests/SearchUITests`), aprimorado pós-build `18` com barra superior destacada em camada sobreposta (`safeAreaInset`), controles sempre em Liquid Glass nativo mesmo com teclado aberto e contraste corrigido, cartões de histórico em camadas com ícones coloridos por categoria e placeholder aleatório contínuo de categorias + buscas/locais/cidades do usuário (`10` termos salvos) (`6f9790a`, `47bf425`; [run `48175932535`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48175932535)). Tocar em um item de `Recentes` agora leva ao local e abre a ficha do POI sem iniciar a navegação imediatamente (`389d8fc`; teste `testTappingRecentOpensPlaceDetailWithoutNavigating` aprovado no [run `48325293695`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48325293695)).
  - Bússola, câmera e controles (`Sources/Vou.swift`, `6f9790a` e `389d8fc`): na bússola, adicionada `.contentShape(Circle())` `44×44`, sincronização inicial e cancelamento do retorno automático no reset para o norte; remoção de `.id(cameraRequest.id)` no `Satellite` para animar suavemente foco na minha localização, foco em local e alternância `3D`/`2D`, com retorno automático por inatividade limitado apenas à navegação ativa.
  - Redesign do painel de Detalhes de locais (POI) (`f4aea8f`, `837b19d` — `Sources/PlaceDetailPanel.swift`, `Sources/{pt-BR,en,es}.lproj/PlaceDetail.strings`, integração em `Sources/Vou.swift` e teste `testPlaceDetailPanelCompactAndExpanded`), folha inferior completa com botão **"Abrir ficha completa do Apple Mapas"** (`.mapItemDetailSheet(..., displaysMap: false)` no iOS 18+), arrasto corrigido em `coordinateSpace: .global` (sem tremor) e animação suave de subida/descida ao abrir e fechar (`setSelectedPlace`).
- **Compilado (IPA):** `1.11.0 (build 18)`, commit `06f27c21659f784af62ceb75013fe232811f04d9`, assinada e verificada pelo GitHub Actions ([Execução](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48097393036) · [IPA direto](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48097393036/artifacts/16185508138) · `SHA-256: 37f046d6fc2d4e313d539009052c420ff6f088aee8147910f19530b93cb93f43`). Builds anteriores: `17` (`bf75ece`) e `16` (`5bd70ca`). Próxima build livre global: **`19`** (ver `HANDOFF.md` da `main`).
- **Confirmado no iPhone:** teste da build `18` validou fluidez após correção de tremor/subida do POI e motivou o redesign em camadas + Liquid Glass + sugestões aleatórias da busca + correção da bússola (estes últimos **no código** após build `18`; próxima build livre global para IPA: **`19`**).
- **Pendente no escopo 1.11:** abertura animada, idiomas (inglês/espanhol no restante do app + decisão sobre guia de voz), redesign de Configurações, polimento visual geral e validação final no iPhone após estes ajustes.

## Próximo passo imediato
1. Validar no Xcode (`overlane-1.11` já conectada no WSM) ou gerar a build **`19`** via GitHub Actions quando o usuário solicitar.
2. Avançar nos itens restantes da 1.11 (Configurações, idiomas no restante do app, abertura animada).

## Bloqueios / atenção
- Não integrar mudanças de câmera da `overlane-1.1` antes da aprovação da build `15` (sucessora da `14`) em movimento no iPhone.
- Ambas as branches editam `Sources/Vou.swift`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 09/12/2026 | Antigravity | `389d8fc` | Toque no histórico abre o local e a ficha do POI sem iniciar navegação; removida recriação do mapa (`.id`) para animar suavemente localização, lugares e `3D`/`2D`; retorno automático limitado à navegação ativa; teste `testTappingRecentOpensPlaceDetailWithoutNavigating` aprovado ([run `48325293695`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48325293695)). | Testar no Xcode / iPhone ou gerar build `19` quando solicitado. |
| 08/12/2026 | Antigravity | `6f9790a` / `47bf425` | Camada superior dedicada na busca + controles em Liquid Glass nativo com teclado aberto e contraste corrigido + cartões em camadas + placeholder aleatório contínuo (categorias e histórico) + correção do botão da bússola; aprovado no simulador ([run `48175932535`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48175932535)). | — |
| 08/12/2026 | Antigravity | `06f27c2` (build `18`) | Compilado e assinado o IPA `Overlane-1.11.0-build-18.ipa` ([run `48097393036`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48097393036), `SHA-256: 37f046d6fc2d4e313d539009052c420ff6f088aee8147910f19530b93cb93f43`) com as correções de `b53ce6e`. | Validar build `18` no iPhone. |
| 07/12/2026 | Antigravity | `b53ce6e` | Gestos migrados para `coordinateSpace: .global` (elimina tremor ao puxar busca e POI) e POI separado com `.transition(.move(edge: .bottom))` + `setSelectedPlace` (subida/descida suave); aprovado no run `47963483058`. | — |
| 07/12/2026 | Antigravity | `bf75ece` (build `17`) | Compilado e assinado o IPA `Overlane-1.11.0-build-17.ipa` ([run `47959100330`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47959100330), `SHA-256: 69712ec5452ddfb7e1757e5c9f34964a6e07603d73e7a081c71a1ea3b44f097d`), com os refinamentos de `9865db3`. | Instalar e validar a build `17` no iPhone. |
| 07/12/2026 | Antigravity | `9865db3` | Alça da busca mantida com teclado aberto + fechamento por arrasto no topo + abertura animada suave; POI ajustado para porção inferior completa e texto `"Abrir ficha completa do Apple Mapas"` (aprovado no run `47951102801`). | — |
| 07/12/2026 | Codex | `5bd70ca` | Corrigi o comando de assinatura no workflow da 1.11 e gerei o IPA validado da build 16. | Testar o design da build 16 no iPhone. |
| 06/12/2026 | Antigravity | Panel POI (`Sources/PlaceDetailPanel.swift` + wiring) | Implementado o redesign do painel de Detalhes de locais (POI) compacto/expandido, localizado em PT/EN/ES, com `SFSafariViewController` e `.mapItemDetailSheet` in-app no iOS 18+, mais teste de UI no simulador. | Confirmar CI (`Validar busca do Overlane`) na `overlane-1.11` e seguir para Configurações / idiomas / abertura animada. |
| 06/12/2026 | Antigravity | Infra CI/Handoff (`22718ab`) | Adicionados `AGENTS.md`, `HANDOFF.md`, `.github/workflows/build-ios.yml` (`workflow_dispatch`, bundle ID `app.topaz5224.elephant1433`, SHA-256) e `.github/workflows/test-search.yml` na `overlane-1.11`; `Validar busca do Overlane` passou (`47693853876`). | Avançar no redesign de POI / UX. |
