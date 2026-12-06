# Instruções do projeto — Overlane Maps

## Repositório e arquivo local
- O código oficial versionado fica em `z9hznzgzzt-cyber/MapApp`.
- A pasta local do usuário (`Overlane Maps`, fora do Git) guarda IPAs, ZIPs, patches, medições e a documentação detalhada de séries e builds.

## Branches oficiais
- `main`: linha estável de referência (`1.0.10`, commit `ae2c46f`).
- `overlane-1.1`: frente de câmera e enquadramento.
- `overlane-1.11`: frente de interface e experiência de uso (baseada na `1.0.10`).
- Não criar branches descartáveis de build; usar `workflow_dispatch` nos workflows oficiais.

## Regra das 3 camadas (obrigatória)
Nunca misturar **no código**, **compilado (IPA)** e **confirmado no iPhone**. Aprovações de builds anteriores nunca são transferidas automaticamente para uma nova build.

## Versões e contador único de build
- `MAIOR.MENOR.CORREÇÃO` evolui conforme o tamanho da atualização; séries paralelas (`1.1` e `1.11`) podem coexistir (`1.11.0 > 1.1.0` no iOS).
- `CURRENT_PROJECT_VERSION` segue um **contador único global** como convenção do Overlane. Antes de reservar número para um novo IPA, conferir o `HANDOFF.md` da `main` e das duas branches ativas (próxima prevista: **15**; `overlane-1.11` ainda está em `10`). Nunca gerar IPA sem confirmar que o número está livre.
- Identidade do app nos IPAs de teste: `app.topaz5224.elephant1433` (aplicada pelo provisioning profile no CI; `project.yml` mantém `com.pedro.MapApp`).

## Zona de conflito (`Sources/Vou.swift`)
As branches `overlane-1.1` e `overlane-1.11` alteram `Sources/Vou.swift`. Manter mudanças de câmera isoladas na `1.1` e mudanças de UX na `1.11`. Só integrar `1.1` → `1.11` após validação em movimento no iPhone.

## CI (GitHub Actions e Codemagic)
- `.github/workflows/build-ios.yml`: `workflow_dispatch` em qualquer branch oficial para gerar IPA assinado, validar `codesign`, perfil, `CFBundleIdentifier`, versão/build e publicar SHA-256 no resumo.
- `.github/workflows/test-search.yml`: valida fronteiras de `RecentPeriod` e `MapAppSearchUITests` no simulador (`overlane-1.11`).
- Codemagic (`codemagic.yaml`): `teste-camera` gera IPA assinado; `teste-busca-simulador` roda `MapAppSearchUITests`.

## Passagem de bastão (Antigravity ↔ Codex)
1. Ao iniciar qualquer tarefa em uma branch, **ler primeiro o `HANDOFF.md`** daquela branch (e o da `main` ao reservar número de build).
2. Ao concluir commit, build ou validação relevante, **atualizar `HANDOFF.md`** com: estado atual, commit SHA, build/IPA, próximo passo objetivo, bloqueios e uma linha na tabela de últimas passagens (`Data | Agente | Commit | Feito | Próximo passo`).
3. Ao arquivar novo IPA ou fechar marco, refletir o resumo também na pasta local `Overlane Maps` quando acessível.
