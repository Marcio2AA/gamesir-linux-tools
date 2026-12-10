# Deadband — fork com correções para o GameSir G7 Pro (firmware 2.55)

Fork de [broroeror/gamesir-linux-tools](https://github.com/broroeror/gamesir-linux-tools)
(Deadband 0.8.0, licença MIT). As mudanças estão no branch **`g7pro-fw255`**,
e os pacotes, nas [releases](https://github.com/Marcio2AA/gamesir-linux-tools/releases).

Testado num **G7 Pro Shadow Ember**: controle com firmware **2.55**, dongle com firmware
**1.57** (`3537:109b` no cabo, `3537:109c` no dongle), no NixOS com kernel 7.3.

## O que muda em relação à 0.8.0

- **Salvar no G7 Pro falhava sem avisar.** Antes de gravar, o app tirava as edições da fila
  e as marcava como salvas. Se a primeira gravação era recusada (por exemplo, sem a regra do
  udev), as edições sumiam e nenhum erro aparecia. Agora cada edição só sai da fila depois de
  gravada, e as falhas são mostradas.
- **Loop "liberar para jogos".** Os modos de jogo HID (`6700`/`6701`) também se chamam
  "GameSir-G7 Pro" e eram tratados como uma edição nova: o app assumia o controle, esperava,
  soltava e tentava de novo, sem parar. Agora são reconhecidos como modo de jogo.
- **Teclas de teclado/mouse no firmware 2.55.** Pelo cabo, o controle recusa. Pelo dongle,
  aceita **uma por sessão USB** e não pode ser no **perfil em uso**. O app grava as teclas por
  último, uma por sessão (reconecta sozinho), e explica quando não é possível.
- **Recusa `3c 06 01`.** O app para de reenviar leituras sem fim e mostra o que fazer.
- **Devolução ao modo de jogo.** Ao liberar ou fechar, o app manda o mesmo init GIP do `xpad`
  e um `SET_INTERFACE(1,0)`. Enquanto quer configurar, mantém
  `$XDG_RUNTIME_DIR/deadband-g7-config.lock`, que um script do udev respeita.
- **AppImage:** passa a incluir `libzstd` e `libxcb-cursor`. Sem a `libzstd`, o QtCore não
  carregava no `appimage-run` do NixOS.

## Ajustes do sistema para o firmware 2.55 (opcionais)

No firmware 2.55 o Linux precisa de três ajustes: um parâmetro do kernel, uma regra que tira
o `xpad` **só** das interfaces GIP (`ff/47`) da GameSir e um script do udev que coloca o controle no
modo de jogo. Os pacotes instalam esses arquivos **desativados**, porque mudam o comportamento
de outros controles GameSir. Para ativar, veja
[`packaging/extras/g7pro-fw255/README.md`](packaging/extras/g7pro-fw255/README.md).

## Pacotes

| Arquivo | Para | Observação |
|---|---|---|
| `Deadband-*-x86_64.AppImage` | qualquer distro | já inclui Python, Qt, hidapi e libusb |
| `deadband_*_amd64.deb` | Debian, Ubuntu, Mint… | o mesmo conteúdo do AppImage em `/opt/deadband` |
| `deadband-*.x86_64.rpm` | Fedora, openSUSE… | idem |
| `deadband-*-any.pkg.tar.zst` | Arch e derivados | nativo: usa `python`, `pyside6`, `python-hidapi` e `libusb` do sistema |
| `packaging/PKGBUILD.g7fix` | Arch (makepkg) | compila a partir deste branch |

Os pacotes instalam a regra do udev `70-gamesir.rules`. Depois de instalar, desconecte e
reconecte o controle.

Para gerar os pacotes: `VERSION=0.8.0+g7fix1 ./packaging/build-packages.sh` (precisa do `nfpm`).

---

**English summary:** fork of Deadband 0.8.0 with fixes for the GameSir G7 Pro on pad firmware
2.55 / dongle 1.57: G7 Save no longer drops edits silently, no claim/release loop on the HID
game identities, keyboard/mouse binds written the way this firmware accepts them (dongle only,
one per USB session, not on the running profile), game-mode handoff on release, and AppImage
library fixes. Opt-in system helpers in `packaging/extras/g7pro-fw255/`. Packages: AppImage,
.deb, .rpm, Arch.
