---
name: rn-testing
description: >-
  Autonomous verification and QA skill for React Native and Expo mobile applications.
  Triages native hardware dependencies versus web viability.
  If features are web-viable, executes headless Playwright E2E strictly on Mobile and Tablet responsive viewports
  (Desktop viewports are explicitly excluded), with touch emulation, DOM geometry checks,
  screenshot capture, and multimodal visual inspection following the Orca SDD Tester playbook.
  Routes native hardware-dependent features to Maestro.
---

# React Native & Expo Verification Protocol (`rn-testing`)

This skill governs how an autonomous **QA / Tester Agent** verifies functionality and user experience for **React Native (Bare & Expo)** mobile projects inside an Orca SDD pipeline or standalone QA pass.
It enforces a **Triage Gate**: testing web-viable flows rapidly in headless Playwright across mobile and tablet viewports, while routing hardware-dependent flows (Camera, Sensors, Bluetooth, Native ML/SQLite) to Maestro on physical or emulated devices.

> [!IMPORTANT]
> **Golden Viewport Scope Rule (Mobile & Tablet Only):**
> - For React Native mobile apps, UI verification requires **ONLY 2 viewports**:
>   1. **Mobile Responsive:** `390x844` (iPhone 14/15, Pixel)
>   2. **Tablet Responsive:** `768x1024` (iPad Mini / iPad Air, Android Tablet)
> - **NEVER test or fail mobile apps on Desktop viewports (`1440x900` or wider).**
>   Stretched layouts or horizontal whitespace on a full desktop browser window are expected for mobile-first UIs and must never trigger a `FAIL`.

---

## 1. Pipeline Path & Workspace Resolution

Before running checks, resolve the shared `.pipeline/` directory in the **Main Repository Root**:

```bash
MAIN_ROOT=$(git worktree list --porcelain | head -n 1 | sed 's/^worktree //')
PIPELINE_DIR="${MAIN_ROOT}/.pipeline/<feature-slug>"
mkdir -p "${PIPELINE_DIR}/screenshots"
```

Verify that `${PIPELINE_DIR}/spec.md` and `${PIPELINE_DIR}/changes.md` exist when running inside an SDD pipeline.

---

## 2. Phase 1: Native Dependency & Web Viability Triage

Read `${PIPELINE_DIR}/spec.md` and inspect modified files in `${PIPELINE_DIR}/changes.md`, then choose the verification path:

```mermaid
flowchart TD
    A["Inspect Feature Scope & Changes"] --> B{"Depends on Native Hardware?"}
    B -->|"NO (UI, Forms, State, HTTP API, Nav)"| C["PATH A: Playwright Web Mobile + Tablet Verification"]
    B -->|"YES (Camera, BLE, Sensors, Native ML)"| D{"Web Mock / Fallback Exists?"}
    D -->|"Yes"| C
    D -->|"No (Native Runtime Required)"| E["PATH B: Maestro Native (ADB / Simulator)"]
```

### Native Dependency Checklist
- [ ] Camera hardware (`expo-camera`, `react-native-vision-camera`)
- [ ] Biometrics, gyroscope, accelerometer (`expo-sensors`, FaceID / TouchID)
- [ ] Bluetooth / BLE / NFC
- [ ] Native on-device AI engines (`.tflite`, `.onnx`, CoreML, NNAPI)
- [ ] Push notifications or background geolocation
- [ ] Native SQLite / SecureStore without a web fallback

**Routing Decision:**
- **Choose PATH A (Playwright Web):** Pure UI screens, form validation, tab/stack navigation, state management (Zustand/Redux), HTTP APIs, or native modules with web stubs/mocks.
- **Choose PATH B (Maestro Native):** Flows requiring native iOS/Android runtime or real hardware/sensor execution.

---

## 3. PATH A: Playwright Web (Mobile & Tablet Responsive Verification)

### Step 1: Safe Expo / Metro Web Startup (Zero Zombie Processes)
Never leave a blocking foreground dev server running.
Always wrap the server inside a self-cleaning subshell with `trap`:

```bash
(
  PORT=8082

  # Start Expo Web in the background
  npx expo start --web --port $PORT > /tmp/expo-web.log 2>&1 &
  SERVER_PID=$!
  trap "kill -9 $SERVER_PID 2>/dev/null || true" EXIT

  # Wait for Metro Bundler readiness (max 30s)
  READY=0
  for i in $(seq 1 30); do
    if curl -s "http://localhost:$PORT" > /dev/null 2>&1; then
      READY=1
      break
    fi
    sleep 1
  done

  if [ $READY -eq 0 ]; then
    echo "ERROR: Expo Web failed to boot within 30s."
    tail -n 40 /tmp/expo-web.log
    exit 1
  fi

  # Run Playwright suite for Mobile & Tablet viewports
  npx playwright test --config e2e/playwright.config.ts > /tmp/playwright.log 2>&1 || true
  tail -n 40 /tmp/playwright.log
)
```

---

### Step 2: Playwright Configuration for Mobile & Tablet Emulation
Configure Playwright to run strictly across **Mobile (`390x844`)** and **Tablet (`768x1024`)**:

```typescript
// e2e/playwright.config.ts
import { defineConfig, devices } from '@playwright/test';

export default defineConfig({
  testDir: './e2e',
  timeout: 30000,
  use: {
    baseURL: 'http://localhost:8082',
    headless: true,
  },
  projects: [
    {
      name: 'mobile',
      use: {
        ...devices['iPhone 14'],
        viewport: { width: 390, height: 844 },
        hasTouch: true, // Required so React Native Pressable/touch handlers fire
        isMobile: true,
        deviceScaleFactor: 3,
      },
    },
    {
      name: 'tablet',
      use: {
        ...devices['iPad Mini'],
        viewport: { width: 768, height: 1024 },
        hasTouch: true,
        isMobile: true,
        deviceScaleFactor: 2,
      },
    },
  ],
});
```

---

### Step 3: Programmatic DOM Geometry & Layout Guardrails
Embed DOM geometry assertions in Playwright specs for both Mobile and Tablet viewports:

```typescript
// 1. Horizontal overflow check (critical defect on Mobile & Tablet)
const hasOverflow = await page.evaluate(() => {
  return document.documentElement.scrollWidth > document.documentElement.clientWidth;
});
expect(hasOverflow, 'Screen has unintended horizontal scroll overflow').toBe(false);

// 2. Broken images or missing assets
const brokenImages = await page.evaluate(() => {
  return Array.from(document.querySelectorAll('img'))
    .filter(img => !img.complete || img.naturalWidth === 0)
    .map(img => img.src);
});
expect(brokenImages, 'Broken images detected').toEqual([]);
```

---

### Step 4: Screenshot Capture & Multimodal Visual Inspection
Save screenshots directly into `${PIPELINE_DIR}/screenshots/`:
- `01-mobile-default-390x844.png`
- `02-tablet-default-768x1024.png`
- `03-interactive-state.png` (modal/drawer open or active form entry)
- `04-feedback-state.png` (validation error, toast, or empty state)

```typescript
// Mobile screenshot
await page.screenshot({
  path: `${process.env.PIPELINE_DIR}/screenshots/01-mobile-default-390x844.png`,
  fullPage: false
});

// Tablet screenshot
await page.screenshot({
  path: `${process.env.PIPELINE_DIR}/screenshots/02-tablet-default-768x1024.png`,
  fullPage: false
});
```

#### 5-Point Mobile & Tablet UI/UX Rubric
Inspect every `.png` using your harness's image-capable reader against these 5 criteria:
1. **Safe Area & Edge Padding (Mobile & Tablet):** Content and buttons never clip into top notches, status bars, or bottom home indicators.
2. **Responsive Adaptation (Mobile vs. Tablet):**
   - **Mobile (`390x844`):** Content stacks cleanly without narrow, crushed text columns.
   - **Tablet (`768x1024`):** Cards and grids distribute evenly without stretched/distorted icons or media.
   - *(Reminder: Ignore Desktop viewports entirely.)*
3. **Touch Targets:** Interactive buttons and icons provide at least a `44x44px` hit target.
4. **Typography & Multi-Script Diacritics:** Text wraps cleanly without unexpected line breaks, icon overlap, or truncated diacritics (`numberOfLines`).
5. **Zero Data / State Leaks:** No raw `undefined`, `null`, `NaN`, `[object Object]`, or untranslated i18n keys are visible.

If any criterion fails, mark **`STATUS: FAIL`** with screenshot paths and root-cause diagnostics for Coder.

---

## 4. PATH B: Maestro Native Verification

When the Triage Gate determines native device execution is required:
1. **Verify Connected Device / Emulator:**
   ```bash
   adb devices
   ```
   If no device or simulator is attached, record the requirement in `test-results.md` and halt gracefully.
2. **Generate Maestro Flow (`${PIPELINE_DIR}/flow.yaml`):**
   ```yaml
   appId: <app-id> # e.g., com.example.mobile
   ---
   - launchApp:
       clearState: true
   - assertVisible: "<Text or testID>"
   - tapOn: "<Button Text>"
   - takeScreenshot: ${PIPELINE_DIR}/screenshots/01-native-screen.png
   ```
3. **Execute Flow:**
   ```bash
   maestro test "${PIPELINE_DIR}/flow.yaml" > /tmp/maestro.log 2>&1 || tail -n 30 /tmp/maestro.log
   ```
4. **Inspect Screenshots:** Review `${PIPELINE_DIR}/screenshots/*.png` against the 5-Point Mobile & Tablet UI/UX Rubric.

---

## 5. Output Deliverable (`${PIPELINE_DIR}/test-results.md`)

**Line 1 MUST be `STATUS: PASS` or `STATUS: FAIL`**:

```markdown
STATUS: PASS | FAIL
TIMESTAMP: <ISO-8601>
VERIFICATION_PATH: WEB_PLAYWRIGHT | MAESTRO_NATIVE
VIEWPORTS_VERIFIED: Mobile (390x844), Tablet (768x1024) [Desktop Excluded]

## 1. Acceptance Criteria Coverage Matrix
- [PASS/FAIL] AC 1: <Description> - Verified by `<test-file>:<test-name>`
- [PASS/FAIL] AC 2: <Description> - Verified by `<test-file>:<test-name>`

## 2. Execution Summary
- Test Runner: Playwright (Mobile 390x844 & Tablet 768x1024) | Maestro CLI
- Unit/Component Tests: <X passed, Y failed>
- E2E Tests: <X passed, Y failed>

## 3. DOM Geometry & Layout Guardrails
- Zero Horizontal Overflow (Mobile & Tablet): <PASS | FAIL>
- Broken Assets / Images: <PASS | FAIL>

## 4. Multimodal UI/UX Inspection (5-Point Rubric)
- **Screenshots Analyzed (`${PIPELINE_DIR}/screenshots/`):**
  - `01-mobile-default-390x844.png` - [PASS | FAIL]
  - `02-tablet-default-768x1024.png` - [PASS | FAIL]
  - `03-interactive-state.png` - [PASS | FAIL]
- **Vision Findings:** <Concrete alignment, typography, touch-target, and safe-area observations>

## 5. Actionable Failure Diagnostics (If STATUS: FAIL)
- **Failure 1:** `<file:line>` - Defect summary and root cause for Coder.
```
