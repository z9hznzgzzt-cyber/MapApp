# Handoff — `overlane-1.1` (Câmera)

## Estado atual
- **Último commit de código/versão:** `ef5eeba88be252e698d5906580779b5f55ca17aef` (build `14` registrada; o IPA da build `14` foi gerado a partir do commit `911719f6d67c58c01e70e2df1ef7ed0649911d2d` em `build-overlane-1.1.0-14`).
- **No código / compilado (`1.1.0`, build 14):**
  - Ângulo 3D padrão de 35° em relação ao solo (55° de pitch no MapKit); 2D em 0°.
  - Zoom-base por velocidade: 200 m (0 km/h), 250 m (30 km/h), 300 m (60 km/h), 500 m (110 km/h).
  - Antecipação de conversões: 1 km (até 60 km/h) até 5 km (a 110 km/h), podendo abrir além de 500 m se a geometria exigir; após disparo, mantém a conversão como referência durante a freada.
  - Modo rotatória: 2D temporário com norte fixo quando a navegação está em 3D, retornando ao 3D na saída.
  - Ponto azul: ancorado via projeção do mapa aproximadamente na altura da atribuição da Apple Maps.
- **Confirmado no iPhone em builds anteriores (NÃO transferido para a build 14):**
  - Build 13 (05/12/2026, iPhone parado): altura do ponto azul aprovada.
  - Versão anterior à build 14 (teste curto em movimento): direção da câmera e região do ponto azul avaliadas positivamente.
- **Pendente em campo na build 14:** validação completa em movimento no iPhone (enxergar ponto azul, percurso até a curva e início da via de saída abaixo do balão e acima dos controles, com instrução curta e longa, em retrato e paisagem, incluindo freada, semáforo e rotatória).
- **Próxima build prevista no contador global:** **15** (sempre conferir o `HANDOFF.md` da `main` e de `overlane-1.11` antes de reservar).

## Próximo passo imediato
1. Executar a validação em movimento da **build 14** no iPhone.
2. Quando for gerar a próxima build da série, atualizar `CURRENT_PROJECT_VERSION` em `project.yml` e acionar `.github/workflows/build-ios.yml` via `workflow_dispatch` direto na `overlane-1.1` (sem criar branch descartável).

## Bloqueios / atenção
- Não integrar `overlane-1.1` → `overlane-1.11` antes da aprovação da câmera em movimento no iPhone.
- Ambas as branches editam `Sources/Vou.swift`.

## Últimas passagens de bastão

| Data | Agente | Commit | Feito | Próximo passo |
| --- | --- | --- | --- | --- |
| 06/12/2026 | Antigravity | Infra CI/Handoff | Adicionados `AGENTS.md`, `HANDOFF.md` e `.github/workflows/build-ios.yml` padronizado (`workflow_dispatch`, dupla cópia de perfil, validação de bundle ID `app.topaz5224.elephant1433` e SHA-256 no resumo). | Validar build 14 em movimento no iPhone e testar `build-ios.yml` na próxima build. |
