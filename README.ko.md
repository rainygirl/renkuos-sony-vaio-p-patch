# Sony VAIO P Haiku OS 패치 스크립트

English version: [`README.md`](README.md).

이 폴더는 Sony VAIO P (VGN-P70H_G)에서 ACPI를 켜고 Safe Mode 없이 정상 부팅/설치/동작하도록 만든 패치를, [Haiku](https://www.haiku-os.org/)에서 fork된 운영체제 [RenkuOS](https://github.com/RenkuOS/Source)에 적용해 **32비트** ISO로 빌드하는 스크립트를 담고 있습니다.

패치는 Haiku 자체 소스가 아니라 빌드 시점의 RenkuOS/Source 최신 `main`에 적용됩니다. 빌더가 해당 트리에 `vaio-p-patches.diff`를 적용한 뒤 빌드합니다. diff는 마지막으로 `b2f4bd0324`(2026-12-22의 RenkuOS `main`)에 맞춰 다시 만들고 확인했습니다. 정확히 그 커밋으로 빌드하려면 `RENKU_REF=b2f4bd0324`를 지정하세요.

RenkuOS는 x86_64 이미지를 배포하지만 VAIO P의 Atom Z520은 long mode가 없어 실행할 수 없습니다. 이 프로젝트는 최신 소스를 `x86_gcc2h` 하이브리드로 빌드합니다.

## 현재 ISO

`renku-vaio-p-current.iso.gz`는 RenkuOS/Source 커밋
`b2f4bd0324`(2026-12-22의 `main`)에 이 저장소의 패치와
[`wpa_supplicant/`](wpa_supplicant/)의 패치된 wpa_supplicant를 넣은 것입니다.
[GitHub 릴리스에서 다운로드](https://github.com/rainygirl/renkuos-sony-vaio-p-patch/releases/tag/2026.12.26)한 뒤
`gunzip`으로 압축을 풀어 USB에 쓰면 됩니다.

- `renku-vaio-p-current.iso.gz` SHA-256: `c54509e520b6deb8df5a6d48aa8c9db0541c28016e9843c74747f55377108376`
- `renku-vaio-p-current.iso` (압축 해제 후) SHA-256: `ed06a106248c5ef82803190a83050de262327864d54cacce20d35f218c22cfd3`

VAIO P와 같은 CPU로 설정한 QEMU(`qemu-system-i386 -cpu n270 -smp 1`)에서
Welcome 창까지 부팅되고, "Try it out"으로 Deskbar와 Tracker가 뜬 데스크톱까지
올라오는 것을 확인했습니다. 같은 시스템 패키지를 먼저 VAIO P에 설치해 보았고,
CPU 2개, Wi-Fi 자동 접속, Bluetooth, CodyCam 카메라 영상, Fn 밝기 키가 모두 동작했습니다.

## 전원을 켤 때 반복 재부팅은 정상입니다

VAIO P는 두 번째 CPU를 항상 띄울 수 있는 것이 아닙니다: 응답 여부는 전원을 켤 때마다 펌웨어가 정하고, 결과를 바꿀 수 있는 유일한 방법은 POST를 한 번 더 하는 것이었습니다. 그래서 응답이 없으면 부트로더가 **일부러 재부팅**해 다시 시도하며, 이때 아래 메시지가 나옵니다:

```
SMP: second CPU did not answer. Rebooting on purpose to re-roll the firmware state.
This is expected and may repeat several times before the machine finishes booting.
```

- **최대 8번**까지 재시도합니다. 한 번에 약 30초의 POST가 걸리므로, 문제라고 판단하기 전에 **4~5분**은 기다려 주세요.
- 결과는 둘 중 하나입니다: 두 번째 CPU가 응답해 **CPU 2개**로 부팅되거나, 8번을 모두 쓰고 **CPU 1개**로 부팅됩니다. 어느 쪽도 고장이 아닙니다.
- 비정상인 경우: 같은 메시지가 8번을 훨씬 넘어 계속 반복되거나, `Kernel Debugging Land` / `PANIC` 화면이 나올 때.

부팅이 끝난 뒤 아래 명령으로 그 부팅에서 무슨 일이 있었는지 확인할 수 있습니다:

```sh
grep -iE 'reroll|early wake' /var/log/syslog
```

`AP came up after N deliberate reboot(s)`면 CPU 2개로 성공한 것이고, `AP unresponsive after 8 reroll(s)`면 재시도를 다 쓰고 CPU 1개로 부팅한 것입니다.

## 이 기기에서는 `pkgman update`(또는 HaikuDepot 업데이트)를 실행하지 마세요

`pkgman update`나 HaikuDepot의 "Update"는 온라인 저장소에서 최신 `haiku` 패키지(커널, 모든 커널 add-on, kit 일체를 담고 있음)를 받아와 이 ISO가 빌드될 때 쓰인 것을 그대로 교체해버립니다 — 이 패치들이 적용한 하드웨어 전용 수정 전부가 조용히 무효화됩니다(특히 이 정확한 CPU에서 시스템을 완전히 멈추게 하는 `x86_acpi_cstates`가 다시 켜짐). 실기로 확인됨: 정상 설치되어 잘 부팅되던 시스템이 `pkgman update`를 실행한 직후부터 부팅이 멈췄습니다(HAIKU 로고는 뜨지만 그 뒤로 아이콘이 하나도 안 켜지고 멈추며, DEBUG 옵션을 켜도 출력이 없음 — 이제 이 ISO의 수정이 빠진 시스템으로 재부팅되기 때문입니다). 이 시스템을 업데이트하는 지원되는 방법은 없습니다 — 더 최신 패치 기준으로 다시 빌드하고 재설치하는 것뿐입니다.

## 파일 구성

| 파일 | 설명 |
|---|---|
| `vaio-p-patches.diff` | 위에 설명한 VAIO P 패치를 모두 담은 unified diff입니다. 패치를 적용한 소스 트리에서 `git diff --cached --binary`로 생성합니다. `--binary`가 없으면 바이너리 파일이 "Binary files ... differ" 한 줄로 바뀌고, `git apply`는 이를 말없이 건너뜁니다. |
| `check-vaio-p-patches.sh` | 다시 생성한 diff를 커밋하기 전에 실행합니다(아래 참고). 기준 리비전의 깨끗한 worktree에 `git apply --check`를 한 뒤, 그 결과로 `jam -n @nightly-anyboot`을 실행합니다. |
| `build-vaio-p-iso.sh` | **Linux(amd64)**에서 실행합니다. RenkuOS/Source와 buildtools를 클론하고, 현재 RenkuOS nightly가 빌드된 커밋을 체크아웃해 패치를 적용한 뒤, 32비트 크로스툴체인 빌드와 `jam -q @nightly-anyboot`까지 자동화합니다. |
| `docker-build-vaio-p-iso.sh` | **macOS**에서 실행하는 래퍼입니다. amd64 Docker 컨테이너(`ubuntu:22.04`, Rosetta 가속, 이름 `vaio-p-builder`)를 준비하고 빌드 전체를 Docker named volume에 둔 채 `build-vaio-p-iso.sh`를 실행한 뒤 ISO를 꺼내옵니다. |
| `LICENSE` | 이 패치들이 추가한 신규 코드(특히 `sony_ec`, `intel_est` 드라이버)에 적용되는 MIT 라이선스입니다. |
| `wpa_supplicant/` | Haiku wpa_supplicant용 패치와 이를 빌드한 패키지(`wpa_supplicant-2.11.haiku.1.renku1-1-x86_gcc2.hpkg`)입니다. 이미지에는 HaikuPorts 패키지 대신 이 패키지가 들어갑니다. net_server가 스스로 시작한 접속이 실패해도 이후의 모든 접속 요청을 막는 모달 비밀번호 대화상자를 더 이상 띄우지 않습니다. diff의 `NetServer.cpp` 변경과 짝을 이루며, 이유, 패키지 빌드 방법, 이미지에 들어가는 방식은 그 폴더의 README에 있습니다. |

레거시 `x86_gcc2` 크로스컴파일러는 `-m32` 호스트 지원이 필요한데, macOS와 arm64 Linux 모두 이를 제공하지 않아 macOS에서도, arm64 컨테이너에서도 직접 빌드할 수 없습니다. 그래서 macOS에서는 반드시 `docker-build-vaio-p-iso.sh`를 통해 amd64 Linux 컨테이너 안에서 빌드해야 하며, 래퍼는 다른 아키텍처의 컨테이너를 재사용하지 않도록 확인합니다.

## 사용법

### macOS

```sh
cd tools/vaio-p
./docker-build-vaio-p-iso.sh ~/renku-vaio-p.iso
```

Docker Desktop 설정에서 **Use Virtualization Framework**와 **Use Rosetta for x86/amd64 emulation**을 켜두어야 QEMU 완전 에뮬레이션이 아닌 Rosetta 가속으로 빌드되어 훨씬 빠릅니다 (몇 시간 -> 1~2시간 수준).

### Linux

```sh
cd tools/vaio-p
./build-vaio-p-iso.sh ~/vaio-p-work ~/renku-vaio-p.iso
```

### 환경 변수

- `SKIP_CROSS_TOOLS=1` : 크로스컴파일러가 이미 빌드되어 있으면 재빌드를 생략합니다 (패치만 수정하고 다시 빌드할 때 유용하며, 크로스툴 빌드에만 1~1.5시간이 소요됩니다).
- `RENKU_REF` : 빌드할 RenkuOS/Source의 브랜치/태그/커밋입니다. 기본값은 최신 `main` 커밋입니다. 이전 빌드를 재현하려면 커밋이나 브랜치를 지정합니다.
- `DISTRO_COMPATIBILITY` : `configure --distro-compatibility` 값입니다. 기본값은 RenkuOS nightly와 같은 `default`입니다.
- `IMAGE_LABEL` : `HAIKU_IMAGE_LABEL` 값입니다. 기본값은 nightly와 같은 `RenkuOS`입니다.
- `CONTAINER_NAME` (macOS 래퍼 전용) : 빌드 컨테이너 이름입니다. 기본값은 `vaio-p-builder`입니다.
- `WORK_VOLUME_NAME` (macOS 래퍼 전용) : 소스·툴체인·오브젝트 등 빌드 전체를 담는 Docker named volume입니다. 기본값은 `haiku-vaio-p-work`입니다. macOS 바인드 마운트이면 안 됩니다: 빌드가 파일 타입을 확장 속성으로 읽고 쓰는데, 바인드 마운트(virtiofs)는 이를 지원하지 않습니다.
- `JOBS` : `configure`/`jam` 병렬 작업 수입니다. 기본값은 `nproc`입니다.
- `JAM_TARGET` : 이미지 대신 대상 하나(예: `app_server`)만 빌드합니다. `jam @nightly-anyboot build <대상>`으로 빌드합니다. 이미지 프로필 밖에서는 OpenSSL 빌드 기능이 꺼져 `libbnetapi`/`haiku.hpkg`가 HTTPS 없이 만들어지기 때문입니다. 이미지 빌드는 `lib:libssl`/`lib:libcrypto` 요구가 없는 `haiku.hpkg`를 지우고 다시 만들며, 완성된 패키지도 확인합니다.

### 다시 생성한 diff를 커밋하기 전에

빌드 컨테이너 안(또는 Linux 빌드 호스트)에서, diff를 만든 RenkuOS/Source 체크아웃과 configure된 출력 디렉터리를 지정해 실행합니다:

```sh
./check-vaio-p-patches.sh /path/to/renku /path/to/generated.x86_gcc2h <기준-커밋>
```

`<기준-커밋>`(기본값: 그 체크아웃의 `HEAD`)의 깨끗한 detached worktree에 diff를 적용하고, 거기서 `@nightly-anyboot`을 jam으로 dry run합니다. 작업 트리에만 있고 diff에는 빠진 파일이 있으면 다음 빌드가 아니라 여기서 `don't know how to make <파일>`로 실패합니다. 소스 트리 옆 `vaio-p-packages`에 `build-vaio-p-iso.sh`가 내려받는 패키지가 있어야 합니다. jam이 `PATH`에 없으면 `JAM`을 지정하세요.

Intel 마이크로코드는 이 저장소에 넣지 않습니다. 이미지 빌드가 Intel의 [Intel-Linux-Processor-Microcode-Data-Files](https://github.com/intel/Intel-Linux-Processor-Microcode-Data-Files)에서 고정된 커밋의 파일을 받아 각 파일의 SHA-256을 확인합니다. RenkuOS가 `build/jam/images/definitions/regular`에 둔 목록을 그대로 쓰고, 패치는 여기에 VAIO P의 `06-1c-02`만 더합니다. Intel 라이선스 파일은 마이크로코드 옆에 `LICENSE.intel-ucode`로 설치됩니다.

### `--distro-compatibility default`를 쓰는 이유

RenkuOS nightly가 이 설정으로 빌드하기 때문입니다. 상표가 있는 아트워크를 포함하지 않으므로 설치된 시스템의 바탕화면 로고가 비어 있는데, [`restore-haiku-logo.sh`](restore-haiku-logo.sh)로 되돌릴 수 있습니다. 부팅 화면은 RenkuOS 공식 그대로입니다. 로고 없이 단계 아이콘 한 줄이 나오고, 부팅이 진행되면서 아이콘이 하나씩 R-E-N-K-U-O-S 글자로 바뀝니다.

## 그래픽

이 ISO 에는 이 기기의 Intel SCH US15W(Poulsbo, 이른바 "GMA500")용 작은
드라이버가 들어 있습니다. 덕분에 마우스 포인터를 app_server 가 소프트웨어로
그리지 않고 디스플레이 엔진이 직접 합성합니다. 따로 설치하거나 켤 것은
없습니다 - 패치된 시스템에서 `ls /dev/graphics/` 를 하면 `vesa` 옆에
`poulsbo` 가 보입니다.

이 드라이버는 칩에 들어 있는 PowerVR SGX 2D 엔진도 구동하며 복사·채우기·반전
훅을 제공하지만, app_server 는 이 훅들을 호출하지 않습니다. app_server 는 모든
그리기를 주 메모리의 백버퍼에서 마친 뒤 완성된 사각형만 화면으로 밀어 넣으므로,
프레임버퍼 안에서 복사하는 일 자체가 없습니다. 실기기에서 재 보면 그 백버퍼
작업의 비용이 2D 엔진과 비슷합니다. 3D 가속은 없습니다.

칩의 비디오 오버레이 엔진은 오버레이 훅으로 제공합니다. `B_YCbCr422` 는
1920x1088 까지, `B_RGB32` 는 960x1080 까지 받아 하드웨어로 확대·축소하므로,
MediaPlayer 가 CPU 로 색 변환이나 확대·축소를 하지 않습니다. 버퍼는 GPU 주소표에
묶은 시스템 RAM 이라 720p 와 1080p 가 모두 들어갑니다. 오버레이 레지스터와 켜는
순서, 디스플레이 FIFO 분할은 Alex(ishad0w)가 만든 GMA 500/600 의 공개 드라이버와
문서 [Poulsback](https://github.com/ishad0w/poulsback) 에서 왔고, MIT 인 레지스터
이미지 인코더는 고지와 함께 들어 있습니다. 이 패치의 예전 판은 이 칩에
오버레이가 없다고 하고 RGB 전용 스프라이트 평면을 썼는데, 그것은 틀렸습니다.

패치하지 않은 시스템용으로는 같은 드라이버를
[haiku-gma500-driver](https://github.com/rainygirl/renkuos-gma500-driver) 에서 따로
받을 수 있습니다.

## 비디오

WebPositive에서 YouTube를 포함한 HTML5 비디오가 재생되고, H.264는 GMA500의
비디오 디코더에서 디코딩됩니다. YouTube 360p의 프레임당 CPU는 소프트웨어 17.1 ms
대신 5.8 ms입니다. ISO에는 pkgman.rainygirl.com의 `x86_gcc2-webpositive`
저장소에서 받은 패키지 네 개가 들어갑니다. `haikuwebkit_x86` 1.9.19-30
(HaikuWebKit 1.9.19는 미디어 엔진을 등록하지 않아 `<video>`가 아예 재생되지
않았습니다), Media Kit 디코더 `msvdx_media_x86`, Intel 펌웨어 `msvdx_firmware`,
그리고 이들을 묶는 `webpositive_hwvideo`입니다. 소스와 노트:
[haiku-webpositive-msvdx](https://github.com/rainygirl/renkuos-webpositive-msvdx).
WebPositive 환경변수 `MSVDX_MEDIA=0`은 소프트웨어 디코딩을 강제합니다.
2026.12.26부터 네 패키지는 RENKU 빌드입니다(`haikuwebkit_x86` 1.9.19-30,
`msvdx_media_x86` 1.0.0-4, `msvdx_firmware` 0.30-2, `webpositive_hwvideo`
1.0.0-2). 저장소에 있는 것과 같은 파일입니다.

## CA 인증서

이미지가 기반으로 하는 x86_gcc2 build-packages 스냅샷은 `ca_root_certificates`
2026_07_16에 고정되어 있고, 이 스냅샷은 여기서 올릴 수 없습니다. 그래서 ISO에는
HaikuPorts의 현재 번들 `ca_root_certificates-2026_10_20-1-any.hpkg`가 들어갑니다.
`build-vaio-p-iso.sh`가 내려받아 고정된 SHA-256과 대조합니다. 고정된 번들이 약
6개월보다 오래되면 빌드가 경고합니다. 그때는 `build-vaio-p-iso.sh`의 파일 이름과
해시, 그리고 diff의 `vaioPCaRootPackages` 파일 이름을 바꾸세요.

## 부트 볼륨이 빈 디스크 공간까지 늘어납니다

이미지는 빌드할 때의 크기를 그대로 유지했습니다. 더 큰 디스크에 쓰거나 raw
이미지를 더 큰 가상 디스크로 실행해도 `/boot`의 여유 공간은 약 74 MiB였습니다.
이제 `renku_grow_boot`(`data/launch/user`의 `desktop` job)가 부트 볼륨 바로 뒤의
빈 공간을 부트 볼륨에 붙입니다. RenkuOS arm64의 0046/0108에서 가져왔습니다.

- 부트 볼륨이 홈 폴더를 담은 쓰기 가능한 BFS 볼륨이고, 디스크 전체(파티션
  없음)이거나 뒤에 다른 파티션이 없는 MBR 기본 파티션이며, 그 뒤에 파티션이
  없는 공간이 64 MiB 이상일 때만 무언가를 바꿉니다. 그때는 그 MBR 항목 하나만
  빈 공간까지 늘리고(디스크의 다른 곳은 쓰지 않습니다),
  `~/config/settings/kernel/drivers/bfs`를 쓰고, "Restart" 알림을 띄운 뒤
  재시작합니다. GPT 디스크, 논리 파티션, 뒤에 다른 파티션이 있는 파티션, CD,
  그리고 파티션이 이미 다음 파티션이나 디스크 끝까지 닿아 있는 설치된 시스템은
  건드리지 않습니다.
- 다음 부팅에서 BFS가 볼륨을 마운트하면서 파일 시스템을 파티션 크기까지
  늘립니다(`Volume::_GrowToPartition()`). 저널이 깨끗할 때만 합니다. 설정에는
  볼륨의 현재 블록 수와 파티션의 바이트 크기가 들어 있어서 다른 BFS 볼륨은
  늘어나지 않습니다. 볼륨이 파티션을 다 채우면 `renku_grow_boot`가 설정을
  지웁니다. 재시작은 한 번만 합니다. 볼륨이 늘어나지 않았으면 이후 부팅에서
  늘어납니다.
- BFS 저널이 512 블록 아래로 줄어드는 지점에서 더 늘지 않습니다(2 KiB 블록과
  2048 블록 저널이면 48 GiB, 1 GiB보다 크게 만든 볼륨의 4096 블록 저널이면 약
  112 GiB 더). 파티션도 그 이상으로는 늘리지 않습니다.
- `renku_grow_boot --dry-run`은 무엇을 할지만 출력하고 아무것도 바꾸지 않습니다.

## 다른 주소 공간에서 보낸 TLB 플러시 (Haiku 백포트)

diff에 Haiku 790c7a9315("kernel/x86: Use the correct page directory for TLB
invalidation.", 3214eedc80을 고치는 커밋)를 그대로 넣었습니다. 파일은 upstream과
바이트 단위로 같습니다. `X86VMTranslationMap::Flush()`는 무효화 컨텍스트로 현재
CR3를 넘겼는데, 3214eedc80 이후 CPU는 자기 CR3가 컨텍스트와 다르면 플러시를
건너뜁니다. 그래서 사용자 주소 공간을 다른 주소 공간에서 바꾸면(마지막으로 돈
페이지 디렉터리를 그대로 쓰는 page daemon, page writer 같은 커널 스레드나 다른
팀이 바꾸면) 실제로 그 팀을 실행하던 CPU들이 플러시를 무시하고 낡은 TLB 항목을
그대로 갖고 있었습니다. 이제 컨텍스트는 그 맵 자신의 페이지 디렉터리
(`pgdir_phys`, PAE에서는 컨텍스트 전환 때 CR3에 들어가는 PDPT 주소)입니다.

CPU가 둘 이상일 때만 문제가 됩니다. VAIO P의 Atom Z520은 논리 CPU가 둘이고 PAE
페이징을 씁니다. CPU가 하나면 남는 항목이 없습니다. PCID가 없으니 다른 CR3를
읽어 들이는 순간 사용자 항목은 이미 비워지고, 이 변경으로 그때 건너뛰게 된 로컬
플러시는 원래 필요 없던 것입니다.

QEMU(`-cpu n270`)에서 `kernel_x86`만 다른 두 이미지로 시험했습니다. CPU 두
개인 경우 자체는 거기서 돌릴 수 없었습니다. `-smp 2`로는 이 변경이 있든 없든
부트 로더가 두 번째 CPU를 깨우다가 triple fault를 내고 계속 리셋되어 커널까지
가지 못합니다. CPU 하나로는 각각 50번 부팅해서 양쪽 모두 커널 패닉, KDL, 부팅
실패가 없었습니다. 별개의 페이지 손상 버그는 양쪽에서 다 나왔습니다(Deskbar
파일 손상이 변경 전 4번, 후 2번, 앱 크래시가 6번과 3번). CPU 하나에서는 원래
필요 없던 수정이니 그대로입니다.

## 빌드 후 확인

빌드 자체는 소스 검증일 뿐이며, 실제 검증은 실기기에서만 가능합니다: USB로 ACPI를 켜고 Safe Mode 없이 부팅 -> 내장 디스크에 설치 (DriveSetup으로 Intel 파티션 맵 + BFS 파티션을 먼저 만든 뒤 설치) -> 재부팅까지 확인해야 합니다.

## AI 기여 고지

이 패치는 Claude와 함께 작업해 만들었습니다. 작업은 실제 기기에서 얻은 측정값 — syslog, KDL 세션, 디스어셈블한 DSDT, PCI 설정공간과 물리 메모리 직접 읽기, 제조사 정오표 문서 — 을 근거로 진행했고, 여기 적힌 모든 수정은 문서화 전에 실기에서 검증했습니다. 초안의 여러 결론은 틀렸고 측정 결과가 그것을 반박했기 때문에 바로잡혔습니다. 아직 규명하지 못한 것들은 덮지 않고 미해결로 표시해 두었습니다.

**Haiku 프로젝트는 AI가 개입한 기여를 받지 않으며, 이 내용은 업스트림에 제출된 적이 없고 제출해서도 안 됩니다.** 이것은 기기 한 대를 위한 개인 패치 묶음이고, 수정 대상 코드와 동일한 MIT 조건으로 그 취지에 맞게 공개합니다. 일부를 재사용하신다면 이 고지도 함께 옮겨주시기 바랍니다.
