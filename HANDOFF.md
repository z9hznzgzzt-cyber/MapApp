# Overlane 1.12

## Escopo e estado atual

- **1.12:** melhorar a UI e a UX da navegação, incluindo a prévia antes da viagem. CarPlay está previsto para a 1.2.
- **No código:** revisão `18ce4c5`. Até três rotas selecionáveis, balões de tempo/distância, preferências de pedágio e rodovia, programação por saída ou chegada, Futuras e exclusão por gesto. O horário de saída usa a duração estimada na prévia. A autorização para alertas e som é solicitada ao programar o primeiro lembrete elegível. A viagem permanece salva se a autorização for negada.
- **Compilado:** build 19 preparada no projeto. Compilação no Xcode do WSM e IPA pendentes.
- **Confirmado no iPhone:** validação da 1.12 pendente.

## Próximo passo

No WSM, gerar o projeto com XcodeGen a partir de `project.yml` e abrir `MapApp.xcodeproj` no Xcode. Rodar o esquema MapApp e os testes de busca. No iPhone:
1. Comparar uma, duas e três rotas, inclusive com trecho compartilhado; tocar em linhas e balões, girar e mover o mapa e verificar colisões.
2. Alternar as preferências, fechar a prévia e iniciar pela alternativa escolhida. Conferir enquadramento, recálculo e voz.
3. Programar por saída e chegada. Testar permissão concedida e negada, primeiro plano e tela bloqueada.
4. Reabrir o app e apagar uma entre duas viagens ao mesmo local. Conferir o cancelamento do lembrete correspondente e a independência do histórico.
5. Validar no painel a legibilidade com o teclado e em tamanhos de tela diferentes.

| Data | Agente | Commit | Feito | Proximo passo |
|---|---|---|---|---|
| 10/12/2026 | Codex | `18ce4c5` | Implementação das etapas de prévia, planejamento e lembretes. Conferência estática e exemplos de horários e posições. | Compilar e testar no WSM/iPhone. |
| 10/12/2026 | Codex | `0448fb9` | Prévia implementada; escopo de UI e UX registrado. | Validar no simulador. |
| 10/12/2026 | Codex | b5b7fe8 + d969d02 | Integracao local | Compilar e validar |

# Handoff — `overlane-1.11` (Interface e UX)

## Estado atual
- **Base e último commit de código antes da infra:** base `1.0.10` (`ae2c46f`), último commit de UX em `d15d9e67b1ad68b9e28a54a061424976d37ef93b` (*Estender o fundo dos Recentes por trás do teclado*).
- **No código (`overlane-1.11`):**
  - Ícone claro/escuro (`03d6968`).
  - Telas de boas-vindas e apresentação (`c974783` — `Sources/FirstLaunch.swift`, `Sources/Vou.swift`).
  - Redesign da busca e Recentes com ajuste ao teclado (`1846128`..`d15d9e6` — `Sources/MapSearchPanel.swift` e `Tests/SearchUITests`), aprimorado pós-build `18` com barra superior destacada em camada sobreposta (`safeAreaInset`), controles sempre em Liquid Glass nativo mesmo com teclado aberto e contraste corrigido, cartões de histórico em camadas com ícones coloridos por categoria e placeholder aleatório contínuo de categorias + buscas/locais/cidades do usuário (`10` termos salvos) (`6f9790a`, `47bf425`; [run `48175932535`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48175932535)). Tocar em um item de `Recentes` agora leva ao local e abre a ficha do POI sem iniciar a navegação imediatamente (`389d8fc`; teste `testTappingRecentOpensPlaceDetailWithoutNavigating` aprovado no [run `48325293695`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48325293695)).
  - Bússola, câmera e controles (`Sources/Vou.swift`, `6f9790a` e `389d8fc`): na bússola, adicionada `.contentShape(Circle())` `44×44`, sincronização inicial e cancelamento do retorno automático no reset para o norte; remoção de `.id(cameraRequest.id)` no `Satellite` para animar suavemente foco na minha localização, foco em local e alternância `3D`/`2D`, com retorno automático por inatividade limitado apenas à navegação ativa.
  - Redesign do painel de Detalhes de locais (POI) (`f4aea8f`, `837b19d` — `Sources/PlaceDetailPanel.swift`, `Sources/{pt-BR,en,es}.lproj/PlaceDetail.strings`, integração em `Sources/Vou.swift` e teste `testPlaceDetailPanelCompactAndExpanded`), folha inferior completa com botão **"Abrir ficha completa do Apple Mapas"** (`.mapItemDetailSheet(..., displaysMap: false)` no iOS 18+), arrasto corrigido em `coordinateSpace: .global` (sem tremor) e animação suave de subida/descida ao abrir e fechar (`setSelectedPlace`).
  - Enquadramento ao alternar perspectiva e Recentes (`198574f`): em acompanhamento, o 2D é ancorado na localização e usa a projeção plana ao ajustar o ponto da rota. A busca registra somente os locais selecionados, com deduplicação e reaproveitamento dos detalhes salvos. A compilação para o simulador, a verificação dos grupos de Recentes e os três testes de interface passaram. [Execução](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48336963465).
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
| 09/12/2026 | Codex | `198574f` | Corrigi a ancoragem na troca de perspectiva e registrei locais selecionados pela busca nos Recentes. | Conferir a posição do ponto no iPhone e testar a seleção de um resultado sem iniciar rota. |
| 09/12/2026 | Antigravity | `389d8fc` | Toque no histórico abre o local e a ficha do POI sem iniciar navegação; removida recriação do mapa (`.id`) para animar suavemente localização, lugares e `3D`/`2D`; retorno automático limitado à navegação ativa; teste `testTappingRecentOpensPlaceDetailWithoutNavigating` aprovado ([run `48325293695`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48325293695)). | Testar no Xcode / iPhone ou gerar build `19` quando solicitado. |
| 08/12/2026 | Antigravity | `6f9790a` / `47bf425` | Camada superior dedicada na busca + controles em Liquid Glass nativo com teclado aberto e contraste corrigido + cartões em camadas + placeholder aleatório contínuo (categorias e histórico) + correção do botão da bússola; aprovado no simulador ([run `48175932535`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48175932535)). | — |
| 08/12/2026 | Antigravity | `06f27c2` (build `18`) | Compilado e assinado o IPA `Overlane-1.11.0-build-18.ipa` ([run `48097393036`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/48097393036), `SHA-256: 37f046d6fc2d4e313d539009052c420ff6f088aee8147910f19530b93cb93f43`) com as correções de `b53ce6e`. | Validar build `18` no iPhone. |
| 07/12/2026 | Antigravity | `b53ce6e` | Gestos migrados para `coordinateSpace: .global` (elimina tremor ao puxar busca e POI) e POI separado com `.transition(.move(edge: .bottom))` + `setSelectedPlace` (subida/descida suave); aprovado no run `47963483058`. | — |
| 07/12/2026 | Antigravity | `bf75ece` (build `17`) | Compilado e assinado o IPA `Overlane-1.11.0-build-17.ipa` ([run `47959100330`](https://github.com/z9hznzgzzt-cyber/MapApp/actions/runs/47959100330), `SHA-256: 69712ec5452ddfb7e1757e5c9f34964a6e07603d73e7a081c71a1ea3b44f097d`), com os refinamentos de `9865db3`. | Instalar e validar a build `17` no iPhone. |
| 07/12/2026 | Antigravity | `9865db3` | Alça da busca mantida com teclado aberto + fechamento por arrasto no topo + abertura animada suave; POI ajustado para porção inferior completa e texto `"Abrir ficha completa do Apple Mapas"` (aprovado no run `47951102801`). | — |
| 07/12/2026 | Codex | `5bd70ca` | Corrigi o comando de assinatura no workflow da 1.11 e gerei o IPA validado da build 16. | Testar o design da build 16 no iPhone. |
| 06/12/2026 | Antigravity | Panel POI (`Sources/PlaceDetailPanel.swift` + wiring) | Implementado o redesign do painel de Detalhes de locais (POI) compacto/expandido, localizado em PT/EN/ES, com `SFSafariViewController` e `.mapItemDetailSheet` in-app no iOS 18+, mais teste de UI no simulador. | Confirmar CI (`Validar busca do Overlane`) na `overlane-1.11` e seguir para Configurações / idiomas / abertura animada. |
| 06/12/2026 | Antigravity | Infra CI/Handoff (`22718ab`) | Adicionados `AGENTS.md`, `HANDOFF.md`, `.github/workflows/build-ios.yml` (`workflow_dispatch`, bundle ID `app.topaz5224.elephant1433`, SHA-256) e `.github/workflows/test-search.yml` na `overlane-1.11`; `Validar busca do Overlane` passou (`47693853876`). | Avançar no redesign de POI / UX. |

# Handoff — `overlane-1.1` (Câmera)

## Estado atual
- **No código (`1.1.0`, build 15 preparada em `project.yml` e `Sources/Vou.swift` — ainda NÃO compilada):**
  - **Zoom-base por velocidade:** 200 m (0 km/h) → 270 m (30 km/h) → 400 m (60 km/h) → 560 m (80 km/h) → 800 m (110 km/h).
  - **Velocidade do zoom e semáforo:** taxa proporcional à distância (`~35%/s` abrindo com piso de `45 m/s`; `~40%/s` fechando com piso de `35 m/s`), filtro assimétrico ao frear sem trava de 4 s e proteção contra ruído de GPS até 6 km/h quando parado.
  - **Antecipação dinâmica de conversões:** disparo em 500 m (≤ 60 km/h) → 2.000 m (80 km/h) → 5.000 m (110 km/h), mantendo *"Mantenha-se à direita/esquerda"*; teto de segurança de 10.000 m, cache de projeção (`CachedManeuverFraming`) + fallback geométrico para não congelar perto do horizonte, redução progressiva da margem de saída (`55 m → 12 m` entre 250 m e 60 m) e entrega suave ao zoom por velocidade entre 60 m e 20 m (mantendo a conversão na freada).
  - **Modo rotatória 2D norte fixo:** pareamento de rotatórias em 2 instruções (*"Entre..."* + *"Na rotatória, pegue a Xª saída"*), transição antecipada 25 m antes da entrada, centralização na área livre entre balão e controles e teto próprio de 600 m.
  - **Preservados:** ângulo 3D padrão de 35° em relação ao solo (55° de pitch no MapKit) e alinhamento do ponto azul à atribuição da Apple Maps.
- **Compilado (último IPA arquivado):** `1.1.0 (build 14)` (commit `911719f` preservado em [`arquivo/build-1.1.0-14`](https://github.com/z9hznzgzzt-cyber/MapApp/tree/arquivo/build-1.1.0-14)).
- **Confirmado no iPhone:**
  - Build 13 (05/12/2026, iPhone parado): altura do ponto azul aprovada.
  - Build 14 (06/12/2026, teste em movimento): revelou zoom pouco perceptível, fechamento travado pelo limite linear de `-20 m/s`, congelamento perto do horizonte, disparo urbano cedo (1 km) e falhas de rotatória em 2 passos — motivou a build 15.
  - **Build 15:** ainda não compilada e não testada no iPhone.
- **Próxima build livre no contador global:** **16** (sempre conferir o `HANDOFF.md` da `main` e de `overlane-1.11` antes de reservar).

## Próximo passo imediato
1. Compilar a **build 15** a partir da branch `overlane-1.1` pelo canal disponível (**GitHub Actions** `Build iOS IPA` via `workflow_dispatch`, **Codemagic** `teste-camera`, ou **Xcode** local com `xcodegen generate`).
2. Validar em movimento no iPhone: zoom por velocidade (200–800 m), parada no semáforo, antecipação e fechamento dinâmico em curvas, rotatória 2D e modo paisagem.

## Bloqueios / atenção
- Não integrar `overlane-1.1` → `overlane-1.11` antes da aprovação da câmera em movimento no iPhone.
- Ambas as branches editam `Sources/Vou.swift`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 06/12/2026 | Antigravity | Build 15 (no código) | Aplicados ajustes de zoom (200–800 m), taxa proporcional, desaceleração sem trava de 4 s, antecipação dinâmica (500/2000/5000 m, cache de horizonte e entrega na esquina), correções do modo rotatória e `CURRENT_PROJECT_VERSION: "15"`. | Compilar build 15 (Actions, Codemagic ou Xcode) e testar em movimento no iPhone. |
| 06/12/2026 | Antigravity | `dff6f44` | Adicionados `AGENTS.md`, `HANDOFF.md` e `.github/workflows/build-ios.yml` padronizado (`workflow_dispatch`, dupla cópia de perfil, validação de bundle ID `app.topaz5224.elephant1433` e SHA-256 no resumo). | Validar build 14 em movimento no iPhone e testar `build-ios.yml` na próxima build. |
 
## Ajustes visuais de 11/12/2026

| Data | Agente | Commit | Feito | Próximo passo |
|---|---|---|---|---|
| 11/12/2026 | Codex + Antigravity | Base `37b7b33` | Exclusão vermelha no histórico e em Futuras, cartões arredondados, campos de Saída e Chegada na prévia, padronização dos botões `X`/engrenagem e Iniciar/Programar viagem na prévia e limpeza de código. | Compilar build 19 no GitHub Actions e validar no iPhone. |

Build 19 no projeto. Compilação e validação no iPhone desta revisão pendentes.
