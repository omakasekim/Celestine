# Celestine

오디오 DSP 모듈러 신시사이저 및 오실로스코프 (Audio DSP Modular Synthesizer & Oscilloscope)

오디오 DSP 모듈러 신시사이저 엔진 및 1024포인트 실시간 FFT 스펙트럼 분석기로, 네이티브 바이너리와 약 33 KB(ReleaseSmall) 크기의 독립형 WebAssembly 아티팩트(`-target wasm32-freestanding`)로 컴파일되는 Zig 기반 시스템입니다.

[English Documentation](README.md) • [Interactive WebAssembly Demo](https://omakasekim.github.io/celestine/)

## 아키텍처

- 대역 제한 오실레이터 (Band-Limited Oscillators): 톱니파와 사각파는 PolyBLEP(다항식 대역 제한 스텝), 삼각파는 PolyBLAMP로 보정합니다. 에일리어싱은 줄어들 뿐 완전히 없어지지는 않습니다(측정값은 README.md 참고).
- 상태 변수 필터 (State Variable Filter, SVF): 공진(Resonance/Q) 및 엔벨로프 트래킹을 통해 로우패스, 하이패스, 밴드패스, 노치 출력을 연속적으로 제공합니다.
- 모듈러 변조: 듀얼 오퍼레이터 주파수 변조(FM) 및 가산 합성 라우팅, ADSR 진폭 및 필터 컷오프 엔벨로프를 지원합니다.
- 실시간 FFT 분석기: 인플레이스 Radix-2 Cooley-Tukey 1024포인트 FFT와 Hann 윈도우를 결합하여 512개 스펙트럼 빈을 추출합니다. 창 함수 이득을 보정하므로 빈 중앙의 진폭 0.8 사인파는 어떤 창에서도 0.8로 표시됩니다.
- 런타임 제로 할당: 가비지 컬렉션이나 힙 할당 없이 엔진 자체의 고정 버퍼와 스택 내에서 렌더 루프가 완전히 실행됩니다.

## 0.4.0 변경 사항

- WASM 렌더링 약 1.5배 향상, 출력은 비트 단위로 동일. wasm32에서는 f32 `@min`/`@max`/`std.math.clamp`가 compiler_rt `fminf`/`fmaxf` 호출로 컴파일되어(WebAssembly의 min/max는 NaN을 전파함) 렌더 시간의 약 28%를 차지했습니다. `src/fmath.zig`가 같은 규칙을 wasm32에서 인라인으로 수행하고 다른 타깃에서는 내장 함수를 그대로 쓰므로 네이티브는 변하지 않습니다. Node 8보이스: 337-412 -> 226-260 ns/샘플. 필터의 `@tan`은 그대로입니다.
- 빌드 옵션 `-Dwasm-optimize=small|fast|safe|debug`(기본 `small`)와 `-Dwasm-simd=true`(SIMD128). ReleaseFast + SIMD128은 179-227 ns/샘플(43 KB).

## 0.3.0 변경 사항

- `PolySynth.render`가 128프레임 단위의 보이스 우선(voice-major) 블록으로 렌더링합니다. 블록의 LFO 변조를 먼저 계산한 뒤 각 보이스가 블록 전체를 처리하고, 보이스 순서대로 버스에 더합니다. 각 샘플의 부동소수점 연산과 순서는 이전과 같아 출력이 비트 단위로 동일합니다.
- `celestine bench` 측정(ReleaseFast, Apple M 시리즈, `warm_pad`, 중앙값): 8보이스 211.6에서 149.2 ns/sample(1.42배), 4보이스 96.7에서 82.4 ns/sample. 1보이스와 WebAssembly 빌드의 속도는 그대로입니다.

## WebAssembly 내보낸 API

```c
void celestine_init(float sample_rate);
void celestine_note_on(uint8_t midi_note, float velocity);
void celestine_note_off(void);
void celestine_set_param(uint32_t param_id, float value);
float* celestine_render(uint32_t frames);
float* celestine_get_spectrum(void);
uint32_t celestine_get_spectrum_size(void);
float* celestine_get_buffer_ptr(void);
```

`celestine_set_param`의 매개변수 번호 0-35와 범위는 [README.md](README.md)의 표에 있습니다. 32는 서스테인 페달, 33과 34는 코러스 속도와 깊이, 35는 딜레이 댐핑입니다.

CLI는 알 수 없는 옵션, 프리셋, 값에 대해 stderr 메시지와 종료 코드 2를, 파일 쓰기 실패에는 종료 코드 1을 반환합니다.

## 빌드 및 테스트

```bash
# 단위 테스트 실행
zig build test

# 독립형 WebAssembly 바이너리 및 네이티브 CLI 빌드
zig build -Doptimize=ReleaseSmall
```

## 0.2.0 변경 사항

- 보이스 스틸링과 서스테인 페달을 지원하는 8보이스 `PolySynth`
- 코러스/딜레이 이펙트, LFO, 프리셋
- 나이퀴스트 근처 고공진에서도 안정적인 ZDF 상태 변수 필터
- 창 함수(Hann, Hamming, Blackman-Harris), 서브빈 피크 보간, 스펙트럼 중심/롤오프/평탄도
- 16비트 PCM 및 32비트 float WAV 출력
- CLI: `render`, `chord`, `analyze`, `bench`, `presets` (`--json` 지원, 소수 초 단위 길이 허용)
- WASM: 0.1.0 내보내기를 유지하면서 폴리포니, 프리셋, 파라미터, 텔레메트리 함수 추가

## 라이선스

MIT License - Copyright (c) 2026 Jeong Hoon Kim
