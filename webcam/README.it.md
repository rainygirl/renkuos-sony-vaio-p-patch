# Patch per la webcam del VAIO P

English: [`README.md`](README.md) / 한국어: [`README.ko.md`](README.ko.md) / Italiano: questo file.

Questa cartella contiene le modifiche per la webcam USB (UVC) prese da `../vaio-p-patches.diff`, separate per poterle consegnare a parte. Gli hunk sono copiati senza modifiche: `vaio-p-patches.diff` li contiene ancora, e la build dell'ISO per il VAIO P continua a usare quel file.

Contesto: la fotocamera integrata del Sony VAIO P è un dispositivo UVC USB 2.0 che trasmette in YUY2. L'add-on multimediale `usb_webcam` di Haiku viene distribuito con il supporto UVC escluso dalla compilazione. Anche includendolo, l'acquisizione fallisce a più livelli: l'add-on, lo USB Kit, `usb_raw` e il driver EHCI. Queste patch correggono ciascun livello.

## File

Applicarli in ordine numerico. Ogni diff è un normale `git diff` rispetto alla radice del sorgente. Non ci sono più `03` e `05`: RenkuOS `b70572c9e5` contiene già correzioni equivalenti (vedi sotto), e gli altri numeri restano invariati.

| File | Ambito | Cosa fa |
|---|---|---|
| `01-usb_webcam-uvc.diff` | `src/add-ons/media/media-add-ons/usb_webcam/` (7 file) | Abilita UVC nel Jamfile e corregge il percorso UVC. La correzione principale: `AcceptVideoFrame()` inviava la posizione nella lista (a partire da 0) come indice di frame UVC (a partire da 1), quindi la fotocamera trasmetteva una risoluzione diversa da quella decodificata dall'host. Inoltre: decodifica YUY2 con controlli sui limiti; decodifica di `wMaxPacketSize` ad alta banda; scansione dei pacchetti a passo fisso; acquisizione a doppio buffer con la nuova API Queue/Wait; deframing ancorato ai cambi di FID; scarto dei frame vecchi; niente lampi neri sui frame persi; ordine di chiusura corretto in `StopTransfer()` (causava il panic "USB object did not become idle"); e un lock attorno a `fFrames.AddItem()` nel thread USB. Su `b70572c9e5` sostituisce inoltre il deframer UVC riscritto da RenkuOS in `5f1a56a623` con quello in uso sul VAIO P. |
| `02-usbkit-queued-isochronous.diff` | `usb_raw.cpp`/`.h`, `USBEndpoint.cpp`, `USBKit.h` | Nuove ioctl `B_USB_RAW_COMMAND_QUEUE_ISOCHRONOUS`/`WAIT_ISOCHRONOUS` e `BUSBEndpoint::QueueIsochronous()`/`WaitIsochronous()`. Permettono di tenere in sospeso due trasferimenti isocroni contemporaneamente, così il ciclo di acquisizione non lascia intervalli in cui il dispositivo trasmette a vuoto. Si affiancano alle ioctl di stream isocrono proprie di RenkuOS, che restano invariate come la vecchia ioctl bloccante. **`01` non compila senza questa patch.** |
| `04-codycam.diff` | `src/apps/codycam/VideoConsumer.cpp`/`.h` | Visualizzazione in CodyCam: letterbox invece di stiramento, e rotazione su tutte e tre le bitmap quando i buffer appartengono al producer (corregge una race che causava tearing). Indipendente dalle altre. |
| `06-default-video-input.diff` | `src/servers/media/DefaultManager.cpp`/`.h`, `NodeManager.cpp`/`.h`, `src/apps/codycam/CodyCam.cpp`/`.h` | Un ingresso video predefinito che è sempre una fotocamera esistente. Il media server cercava un ingresso video solo durante un rescan e solo se non ne era impostato nessuno, e non dimenticava mai un nodo scomparso: una volta sostituito il nodo della fotocamera (add-on ricaricato, dispositivo enumerato di nuovo), `BMediaRoster::GetVideoInput()` falliva fino al riavvio dei servizi multimediali, con il nuovo nodo in funzione. Ora un nodo che scompare smette di essere il predefinito, e `GetVideoInput()` senza predefinito sceglie il primo producer video fisico attivo, così come l'ingresso audio predefinito è il primo ingresso fisico reale; una fotocamera salvata come predefinita in Media ha comunque la precedenza quando è presente. CodyCam riceve un menu "Video input" con le fotocamere attive, quella in uso contrassegnata, per passare dall'una all'altra; se non ce n'è nessuna lo indica, e una fotocamera comparsa dopo si può scegliere da lì. Nel passaggio CodyCam mantiene il nodo della sua finestra video, perché rilasciarlo chiude la finestra. Indipendente dalle altre; richiede RenkuOS `d1028141c2` o successivo (vedi sotto). |

Queste patch presuppongono anche una correzione di `BUSBInterface::SetAlternate()`: senza di essa, `EndpointAt()` continua a restituire gli endpoint dell'alternate 0 e non arriva alcun dato isocrono. Non è inclusa qui perché RenkuOS e Haiku master la contengono già.

## Su RenkuOS `b2f4bd0324` e successive (2026-12-22)

RenkuOS ha corretto da sé gli stessi problemi della fotocamera (atomozero `36d4e66bf2`, `937ba97d0d`, `84d0f05801`, `2815b7b17f`: indice di frame, YUY2, limiti, lettura dello stream, scollegamento, e un deframer con lock, scarto del frame più vecchio, risincronizzazione sul FID e scarto dei frame rotti; `9bfe15f03a`: un ingresso video predefinito scomparso viene dimenticato e ricercato). Perciò da `b2f4bd0324` in poi `vaio-p-patches.diff` usa il codice di upstream e non contiene più `01`, `02` e `06`; restano qui, invariati, per `b70572c9e5` e precedenti. Su `b2f4bd0324` né `01` né `06` si applicano, e `02` si applicherebbe ma nulla lo usa. Il menu "Video input" di CodyCam di `06` non c'è nell'immagine compilata da `b2f4bd0324`.

`04`, l'unico dei quattro ancora in `vaio-p-patches.diff`, è stato rigenerato su `b2f4bd0324`: `git apply --check` passa su un checkout pulito di quella revisione.

## Base e verifica

Tutti e quattro i diff sono estratti dal set di patch per il VAIO P su [RenkuOS](https://github.com/RenkuOS/Source), un fork di Haiku, alla revisione `b70572c9e5` (2026-11-30), la revisione da cui si compila l'immagine per il VAIO P. Su un checkout pulito di quella revisione `git apply --check` passa per ciascuno singolarmente e `git apply` di tutti e quattro in ordine riesce. I file risultanti sono identici byte per byte agli stessi file con il set completo applicato, e compilando per `x86_gcc2h` a 32 bit con solo questi quattro diff applicati, ogni file oggetto di `usb_webcam.media_addon`, `CodyCam`, `libdevice.so`, `usb_raw` e `media_server` è identico byte per byte a quello della build in uso sul VAIO P.

- `01` e `02` sono stati riallineati su `b70572c9e5`. RenkuOS ha riscritto il deframer UVC in `5f1a56a623` e ha aggiunto le proprie ioctl di stream isocrono a `usb_raw` e allo USB Kit (pull request #594 e #595), quindi le versioni precedenti non si applicavano più.
- `03` è stata rimossa. RenkuOS ha rielaborato la pianificazione isocrona EHCI (pull request #596 e i commit `ehci:` fino ad `ab491009dd`), e la build in uso sul VAIO P non contiene nessuno dei suoi hunk.
- `05` è stata rimossa. RenkuOS `aff0339349` mantiene in funzione il ciclo degli eventi senza time source, la stessa correzione.
- `06` è invariata. Si appoggia al ripiego sul predefinito salvato del media server, che RenkuOS ha aggiunto in `d1028141c2` ed `e95a210256` (ottobre 2026). L'immagine compilata dal set completo di patch è stata provata in QEMU con una fotocamera sostitutiva (un add-on multimediale di prova con uno o due producer video fisici, e un'applicazione che registra il proprio nodo): il predefinito segue un nodo sostituito, il menu passa da una fotocamera all'altra, e CodyCam si avvia e offre il menu anche senza fotocamere.
- Il set precedente di cinque diff era estratto da RenkuOS `f04d7eb54a` (`hrev60072+55`) e verificato su RenkuOS `68a8443336` e Haiku master `d8655a1bdc` (2026-09-17). Si trova nella cronologia di questo repository fino al commit `deaa354`, e non si applica a `b70572c9e5`.
- Sono state sviluppate ed eseguite sul VAIO P come parte del set completo di patch. Non sono state provate su altro hardware.

```sh
cd /path/to/haiku-or-renku-source
git apply /path/to/webcam/*.diff
```

## Note per i test

- **Sostituire un add-on multimediale senza reinstallare.** Una copia in `non-packaged/add-ons/media` viene caricata *in aggiunta* a quella del pacchetto. Entrambe reclamano la fotocamera e nessuna funziona. Nascondere prima il file del pacchetto con `/boot/system/settings/packages`:

  ```
  Package haiku {
  	BlockedEntries {
  		add-ons/media/usb_webcam.media_addon
  	}
  }
  ```

  Poi copiare l'add-on compilato in `/boot/system/non-packaged/add-ons/media/` e riavviare. Rimuovere la blocklist dopo aver installato un pacchetto con la correzione, altrimenti nasconde anche l'add-on corretto.
- **Lato kernel e kit.** `02` modifica insieme `usb_raw` (kernel) e `libdevice.so`, e i nuovi numeri di ioctl devono coincidere. Distribuirli entrambi, oppure nessuno dei due.
- **Un "nessuna fotocamera" che non lo è.** Senza `06`, `BMediaRoster::GetVideoInput()` può fallire anche se la fotocamera è riconosciuta e produce frame: non è assegnato un ingresso video predefinito, oppure il predefinito è un nodo che non esiste più. Controllare prima nel syslog le righe `usb_webcam deframer`. Con `06` il media server registra `media_server: default video input ... is gone` e `media_server: no default video input; using node ...` quando cambia il predefinito.
- **Non caricare un altro add-on UVC accanto a questo.** Ad esempio [haiku-uvc-webcam](https://github.com/atomozero/haiku-uvc-webcam) e questo `usb_webcam` reclamano lo stesso dispositivo.

## Avviso

Queste patch sono state realizzate da una persona che ha lavorato con Claude, e sono state verificate sul VAIO P reale.

**Il progetto Haiku non accetta contributi realizzati con l'assistenza dell'IA, e nulla di tutto ciò è stato o deve essere inviato upstream.** È pubblicato con gli stessi termini MIT del codice che modifica (vedi `../LICENSE`). Se ne riutilizzate una parte, vi preghiamo di riportare anche questo avviso.
