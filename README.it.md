# Snap Assist

L'affiancamento delle finestre di Windows, su Mac. Aggancia una finestra a metà schermo, poi scegli quale finestra occupa l'altra metà.

[English](README.md) | Italiano

![Snap Assist](docs/screenshot.png)

## Cosa fa

- **Trascina una finestra sul bordo** dello schermo per agganciarla: a sinistra o a destra per metà schermo, in un angolo per un quarto, in alto per tutto lo schermo.
- Dopo che hai agganciato una finestra, **mostra le altre finestre** nella metà libera. Fai clic su una e occupa quello spazio.
- **Trascina la linea tra due finestre** per ridimensionarle entrambe.
- **Tieni premuto Maiusc mentre trascini** una finestra per metterla in un layout, per esempio in terzi o in una griglia 2×2. Puoi creare i tuoi layout.
- **Premi due volte Control** per centrare la finestra che stai usando.
- Funziona insieme a Rectangle, Magnet, alle scorciatoie da tastiera e all'affiancamento di macOS.

## Installazione

1. Scarica il file **.dmg** dall'[ultima versione](https://github.com/Retromadee/snap-assist/releases/latest).
2. Aprilo e trascina **SnapAssist** in **Applicazioni**.
3. Aprila. La prima volta macOS la blocca perché non viene dall'App Store. Vai in **Impostazioni di Sistema › Privacy e sicurezza**, scorri in basso e fai clic su **Apri comunque**.

Oppure con Homebrew:

```sh
brew trust retromadee/tap
brew install --cask retromadee/tap/snap-assist
```

Serve macOS 15 o successivo.

## Permessi

La prima volta che la apri, Snap Assist mostra una piccola finestra con due pulsanti:

- **Accessibilità** (necessario): le permette di spostare e ridimensionare le finestre.
- **Registrazione schermo** (facoltativo): le permette di mostrare le anteprime delle finestre. Senza, vedi le icone delle app.

## Impostazioni

Fai clic sull'icona di Snap Assist nella barra dei menu › **Impostazioni…** per:

- scegliere cosa succede dopo che agganci una finestra (mostrare la scelta, chiedere sempre, o scegliere una finestra al posto tuo),
- attivare o disattivare l'aggancio ai bordi, le anteprime o la linea di ridimensionamento,
- modificare i layout con Maiusc,
- attivare **Avvia al login**.

Consiglio: se usi anche l'affiancamento di macOS, disattiva **Impostazioni di Sistema › Scrivania e Dock › Trascina le finestre sui bordi dello schermo per affiancarle**, così i due non si sovrappongono.

## Aggiornamenti

Gli aggiornamenti arrivano dentro l'app: quando esce una nuova versione, te lo chiede e la installa. I permessi restano.

## Disinstallazione

Fai clic sull'icona › **Esci da Snap Assist**, poi sposta **SnapAssist** nel Cestino.

---

Basata sullo [Snap Assist di Francesco Racano](https://github.com/hellomoto8999/snap-assist). Gratuita e open source (MIT). Sviluppatori: vedi [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
