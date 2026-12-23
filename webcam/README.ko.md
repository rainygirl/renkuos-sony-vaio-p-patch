# VAIO P 웹캠 패치

English: [`README.md`](README.md) / Italiano: [`README.it.md`](README.it.md)

이 폴더는 `../vaio-p-patches.diff`에 들어 있는 USB 웹캠(UVC) 관련 변경을 따로 전달할 수 있게 분리해 둔 것입니다. hunk는 원본 그대로 복사했습니다. `vaio-p-patches.diff`에도 여전히 들어 있고, VAIO P ISO 빌드는 계속 그 파일을 사용합니다.

배경: 소니 VAIO P의 내장 카메라는 YUY2로 스트리밍하는 USB 2.0 UVC 장치입니다. Haiku의 `usb_webcam` 미디어 애드온은 UVC가 빠진 채로 빌드되어 배포됩니다. UVC를 넣어 빌드해도 애드온, USB Kit, `usb_raw`, EHCI 드라이버 여러 계층에서 캡처가 실패합니다. 이 패치들은 각 계층을 수정합니다.

## 파일

번호 순서대로 적용합니다. 각 diff는 소스 트리 루트 기준의 일반 `git diff`입니다. `03`과 `05`는 이제 없습니다. RenkuOS `b70572c9e5`에 같은 수정이 이미 들어 있기 때문이며(아래 참고), 나머지 번호는 그대로 둡니다.

| 파일 | 범위 | 내용 |
|---|---|---|
| `01-usb_webcam-uvc.diff` | `src/add-ons/media/media-add-ons/usb_webcam/` (파일 7개) | Jamfile에서 UVC를 켜고 UVC 경로를 수정합니다. 핵심 버그: `AcceptVideoFrame()`이 0부터 세는 목록 위치를 1부터 세는 UVC frame index로 보내, 카메라가 호스트가 해석하는 것과 다른 해상도로 스트리밍했습니다. 그 외 수정: bounds clamp를 넣은 YUY2 디코딩, high-bandwidth `wMaxPacketSize` 해석, 고정 stride 패킷 순회, 새 Queue/Wait API를 쓰는 이중 버퍼 캡처, FID 기준 deframing, 오래된 프레임 버리기, 프레임 손실 시 검은 화면 깜빡임 제거, `StopTransfer()` 해제 순서 수정("USB object did not become idle" 패닉), USB 스레드의 `fFrames.AddItem()`에 lock 추가. `b70572c9e5`에서는 RenkuOS가 `5f1a56a623`에서 새로 쓴 UVC deframer를 VAIO P에서 쓰는 deframer로 바꿉니다. |
| `02-usbkit-queued-isochronous.diff` | `usb_raw.cpp`/`.h`, `USBEndpoint.cpp`, `USBKit.h` | 새 ioctl `B_USB_RAW_COMMAND_QUEUE_ISOCHRONOUS`/`WAIT_ISOCHRONOUS`와 `BUSBEndpoint::QueueIsochronous()`/`WaitIsochronous()`를 추가합니다. isochronous 전송 두 개를 동시에 걸어둘 수 있어, 캡처 루프에 장치가 데이터를 흘려보내는 빈틈이 생기지 않습니다. RenkuOS 자체의 isochronous stream ioctl 옆에 추가되며, 그 ioctl과 기존 blocking ioctl은 그대로입니다. **`01`은 이것 없이는 컴파일되지 않습니다.** |
| `04-codycam.diff` | `src/apps/codycam/VideoConsumer.cpp`/`.h` | CodyCam 표시 수정: 늘리지 않고 letterbox로 표시, producer가 버퍼를 소유할 때 비트맵 3개를 돌려 써서 tearing 경쟁 조건 해결. 다른 diff와 독립입니다. |
| `06-default-video-input.diff` | `src/servers/media/DefaultManager.cpp`/`.h`, `NodeManager.cpp`/`.h`, `src/apps/codycam/CodyCam.cpp`/`.h` | 기본 비디오 입력이 늘 실제로 있는 카메라를 가리키게 합니다. 미디어 서버는 rescan 때, 그것도 기본값이 비어 있을 때만 비디오 입력을 찾았고, 사라진 노드를 잊지 않았습니다. 그래서 카메라 노드가 바뀌면(애드온 재로드, 장치 재인식) 새 노드가 돌고 있어도 미디어 서비스를 다시 시작할 때까지 `BMediaRoster::GetVideoInput()`이 실패했습니다. 이제 사라진 노드는 기본값에서 빠지고, 기본값이 없을 때 `GetVideoInput()`은 살아 있는 첫 물리 비디오 producer를 고릅니다. 기본 오디오 입력이 첫 실제 물리 입력이 되는 것과 같은 규칙이며, Media에서 기본으로 저장한 카메라가 있으면 그 카메라가 우선합니다. CodyCam에는 "Video input" 메뉴가 생겨 살아 있는 카메라 목록(사용 중인 것에 표시)에서 바꿔 고를 수 있습니다. 카메라가 없으면 없다고 표시하고, 나중에 나타난 카메라도 이 메뉴에서 고를 수 있습니다. 전환할 때 CodyCam의 비디오 창 노드는 유지합니다. 이 노드를 해제하면 창이 닫히기 때문입니다. 다른 diff와 독립이며, RenkuOS `d1028141c2` 이후 트리가 필요합니다(아래 참고). |

이 패치들은 `BUSBInterface::SetAlternate()` 수정도 전제로 합니다. 이 수정이 없으면 `EndpointAt()`이 계속 alternate 0의 endpoint를 돌려줘 isochronous 데이터가 전혀 들어오지 않습니다. RenkuOS와 Haiku master에 이미 반영되어 있어 여기에는 넣지 않았습니다.

## RenkuOS `b2f4bd0324` 이후 (2026-12-22)

RenkuOS가 같은 카메라 문제를 직접 고쳤습니다(atomozero `36d4e66bf2`, `937ba97d0d`, `84d0f05801`, `2815b7b17f`: frame index, YUY2, bounds, 스트림 읽기, 분리, 그리고 lock, drop-oldest, FID 재동기화, 깨진 프레임 버리기가 들어간 deframer; `9bfe15f03a`: 죽은 기본 비디오 입력을 잊고 다시 찾음). 그래서 `b2f4bd0324`부터 `vaio-p-patches.diff`는 upstream 코드를 쓰고 `01`, `02`, `06`을 더 이상 담지 않습니다. 이 세 파일은 `b70572c9e5` 이전용으로 그대로 둡니다. `b2f4bd0324`에는 `01`과 `06`이 적용되지 않고, `02`는 적용은 되지만 쓰는 곳이 없습니다. `06`의 CodyCam "Video input" 메뉴는 `b2f4bd0324`로 만든 이미지에 없습니다.

`04`는 네 개 중 `vaio-p-patches.diff`에 아직 남아 있는 유일한 것으로, `b2f4bd0324` 기준으로 다시 만들었습니다. 그 깨끗한 checkout에서 `git apply --check`가 통과합니다.

## 기준 커밋과 검증

네 diff 모두 VAIO P 이미지를 빌드하는 Haiku fork인 [RenkuOS](https://github.com/RenkuOS/Source) `b70572c9e5`(2026-11-30) 기준 패치 묶음에서 잘라냈습니다. 그 리비전의 깨끗한 checkout에서 각 파일 단독 `git apply --check`가 통과하고, 네 개를 순서대로 `git apply`해도 성공합니다. 적용 결과 파일은 전체 패치 묶음을 적용했을 때의 같은 파일과 바이트 단위로 같고, 이 네 diff만 적용해 32비트 `x86_gcc2h`로 컴파일하면 `usb_webcam.media_addon`, `CodyCam`, `libdevice.so`, `usb_raw`, `media_server`의 오브젝트 파일이 모두 VAIO P에서 돌고 있는 빌드의 것과 바이트 단위로 같습니다.

- `01`과 `02`는 `b70572c9e5`에 맞게 다시 만들었습니다. RenkuOS가 `5f1a56a623`에서 UVC deframer를 새로 썼고, `usb_raw`와 USB Kit에 자체 isochronous stream ioctl을 넣어서(pull request #594, #595) 예전 버전은 더 이상 적용되지 않았습니다.
- `03`은 뺐습니다. RenkuOS가 EHCI isochronous 스케줄링을 다시 작업했고(pull request #596과 `ab491009dd`까지의 `ehci:` 커밋), VAIO P에서 돌고 있는 빌드에는 이 diff의 hunk가 하나도 들어 있지 않습니다.
- `05`는 뺐습니다. RenkuOS `aff0339349`가 같은 수정으로 time source 없이도 event loop가 돌게 합니다.
- `06`은 바뀌지 않았습니다. RenkuOS가 `d1028141c2`와 `e95a210256`(2026년 10월)에서 넣은 미디어 서버의 저장된 기본값 fallback 코드 위에 만든 것입니다. 전체 패치 묶음으로 빌드한 이미지를 QEMU에서 대역 카메라로 테스트했습니다. 대역 카메라는 물리 비디오 producer를 한두 개 만드는 테스트용 미디어 애드온과, 자기 노드를 직접 등록하는 앱입니다. 노드가 바뀌어도 기본값이 따라가고, 메뉴로 두 카메라를 오가며, 카메라가 없어도 CodyCam이 실행되어 메뉴를 보여주는 것을 확인했습니다.
- 예전 다섯 개짜리 묶음은 RenkuOS `f04d7eb54a`(`hrev60072+55`) 기준으로 잘라냈고 RenkuOS `68a8443336`과 Haiku master `d8655a1bdc`(2026-09-17)에서 확인했습니다. 이 저장소의 커밋 `deaa354`까지의 기록에 남아 있으며, `b70572c9e5`에는 적용되지 않습니다.
- 전체 패치 묶음의 일부로 VAIO P에서 개발하고 실행했습니다. 다른 하드웨어에서는 테스트하지 않았습니다.

```sh
cd /path/to/haiku-or-renku-source
git apply /path/to/webcam/*.diff
```

## 테스트할 때 참고

- **재설치 없이 미디어 애드온 교체하기.** `non-packaged/add-ons/media`에 넣은 사본은 패키지 버전을 대체하지 않고 *추가로* 로드됩니다. 그러면 둘이 같은 카메라를 차지하려다 둘 다 동작하지 않습니다. 먼저 `/boot/system/settings/packages`로 패키지 파일을 숨기세요:

  ```
  Package haiku {
  	BlockedEntries {
  		add-ons/media/usb_webcam.media_addon
  	}
  }
  ```

  그다음 빌드한 애드온을 `/boot/system/non-packaged/add-ons/media/`에 넣고 재부팅합니다. 수정이 들어간 패키지를 설치한 뒤에는 이 blocklist를 지우세요. 그대로 두면 수정된 애드온까지 숨겨집니다.
- **커널/킷 짝 맞추기.** `02`는 `usb_raw`(커널)와 `libdevice.so`를 함께 바꾸며, 새 ioctl 번호가 서로 맞아야 합니다. 둘을 같이 배포하거나 둘 다 빼야 합니다.
- **카메라가 없는 것처럼 보여도 아닐 수 있음.** `06`이 없으면 카메라가 인식되어 프레임을 내고 있어도 `BMediaRoster::GetVideoInput()`이 실패할 수 있습니다. 기본 비디오 입력이 지정되지 않았거나, 이미 사라진 노드를 가리키는 경우입니다. 먼저 syslog에서 `usb_webcam deframer` 줄을 확인하세요. `06`이 있으면 미디어 서버가 기본값을 바꿀 때 `media_server: default video input ... is gone`과 `media_server: no default video input; using node ...`를 남깁니다.
- **다른 UVC 애드온과 함께 올리지 마세요.** 예를 들어 [haiku-uvc-webcam](https://github.com/atomozero/haiku-uvc-webcam)과 이 `usb_webcam`은 같은 장치를 차지하려고 충돌합니다.

## 고지

이 패치는 Claude와 함께 작업해 만들었고, 실제 VAIO P에서 검증했습니다.

**Haiku 프로젝트는 AI가 개입한 기여를 받지 않으며, 이 내용은 업스트림에 제출된 적이 없고 제출해서도 안 됩니다.** 수정 대상 코드와 동일한 MIT 조건으로 공개합니다(`../LICENSE` 참고). 일부를 재사용하신다면 이 고지도 함께 옮겨주시기 바랍니다.
