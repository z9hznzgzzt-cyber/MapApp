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
