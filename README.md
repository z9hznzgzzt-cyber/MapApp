# MapApp (SwiftUI + MapKit)

Base de um app iOS que:

- renderiza o mapa com MapKit (SwiftUI `Map`);
- busca POIs (lugares) com `MKLocalSearch`, perto da sua localização;
- traça uma rota até o POI escolhido com `MKDirections` (carro ou a pé).

Esta pasta é a raiz do repositório. O projeto Xcode é gerado no CI pelo XcodeGen (`project.yml`).

## 1. Ajustes antes do primeiro build

- Em `project.yml`, troque `com.seunome` pelo seu bundle ID (o mesmo do App ID / provisioning profile).
- Em `.github/workflows/build-ios.yml`, troque `BUNDLE_ID` pelo mesmo valor.

## 2. Subir para o GitHub

Crie um repositório e envie esta pasta como raiz:

```bash
git init
git add .
git commit -m "MapApp inicial"
git branch -M main
git remote add origin https://github.com/SEU_USUARIO/MapApp.git
git push -u origin main
```

## 3. Secrets do GitHub

Em **Settings > Secrets and variables > Actions**, crie:

| Nome | Conteúdo |
| --- | --- |
| `P12_BASE64` | Certificado `.p12` em base64 (ver abaixo). |
| `P12_PASSWORD` | Senha usada ao exportar o `.p12`. |
| `KEYCHAIN_PASSWORD` | Qualquer senha, usada só no keychain temporário do runner. |
| `PROVISIONING_PROFILE_BASE64` | Arquivo `.mobileprovision` em base64. |
| `PROVISIONING_PROFILE_NAME` | Nome do profile, como aparece no Apple Developer. |
| `TEAM_ID` | Team ID de 10 caracteres da sua conta Apple. |

Opcional, em **Variables**: `CODE_SIGN_IDENTITY` (ex.: `Apple Distribution` se o seu certificado for de distribuição; o padrão é `Apple Development`).

Para gerar o base64 no Windows (PowerShell):

```bash
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\caminho\certificado.p12"))
```

Para o `.mobileprovision`, use o mesmo comando com o arquivo do profile.

Se o certificado for de distribuição com profile **ad hoc**, mude `EXPORT_METHOD` para `ad-hoc` no workflow.

## 4. Rodar o build

Em **Actions > Build iOS IPA > Run workflow**. Ao terminar, baixe o artifact `MapApp-ipa` (um `.ipa`).

## 5. Instalar no iPhone

- Confirme que o UDID do iPhone está registrado no profile (profiles de development e ad hoc só instalam em dispositivos listados).
- Instale o `.ipa` com **Sideloadly** ou **AltStore** no Windows, ou com o Apple Configurator num Mac.
- Conta gratuita: o app expira em 7 dias e precisa ser reinstalado. Conta paga: o profile dura 1 ano.
- Permissão de localização já está configurada no `project.yml`. Na primeira execução, o iOS vai perguntar.

## Estrutura

| Arquivo | Papel |
| --- | --- |
| `project.yml` | Descreve o projeto Xcode (XcodeGen), incluindo o Info.plist. |
| `Sources/MapAppApp.swift` | Entry point do app. |
| `Sources/ContentView.swift` | Mapa, barra de busca, painel do POI e botão de rota. |
| `Sources/MapViewModel.swift` | Localização, busca de POIs, cálculo de rota e câmera. |
| `.github/workflows/build-ios.yml` | Build, assinatura e exportação do `.ipa`. |

## Próximos passos sugeridos

- Filtrar POIs por categoria com `MKLocalSearch.Request.pointOfInterestFilter`.
- Mostrar instruções passo a passo (`route.steps`).
- Abrir a rota no app Mapas com `MKMapItem.openInMaps(launchOptions:)`.
