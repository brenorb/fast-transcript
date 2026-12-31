// Run from the repository root against the verified, locally served automatic site.
// See instant-stt-m1.md. Only the local site and the pinned PT file are allowed.
const { chromium } = require("playwright");
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const { INSTANT_URL, KIT, PT_ARCHIVE } = process.env;
const sha = data => crypto.createHash("sha256").update(data).digest("hex");
const output = "target/instant-bench";

function observeFile() {
    window.instantTiming = {};
    document.querySelector("#audio").addEventListener("change", () => {
        const timing = window.instantTiming;
        const start = performance.now();
        const observer = new MutationObserver(() => {
            const elapsed = (performance.now() - start) / 1000;
            if (document.querySelector("#result:not([hidden]) #text .stamp")) {
                timing.first_s ??= elapsed;
            }
            if (document.querySelector("body:has(#result:not([hidden],.processing)) #again")
                && document.querySelector("#text")?.innerText.trim()) {
                timing.wall_s = elapsed;
                observer.disconnect();
            }
        });
        observer.observe(document.querySelector("#result"), { subtree: true, attributes: true, childList: true });
    }, { once: true, capture: true });
}

async function monitorChrome(browser) {
    if (!process.env.FSCRIPT_FOOTPRINT) return async () => ({});
    const session = await browser.newBrowserCDPSession();
    const { processInfo } = await session.send("SystemInfo.getProcessInfo");
    await session.detach();
    const pid = processInfo.find(p => p.type === "browser")?.id;
    if (!Number.isInteger(pid) || pid <= 1) throw Error("Missing dedicated browser PID");
    const child = require("node:child_process").spawn(process.env.FSCRIPT_FOOTPRINT,
        ["--observe", String(pid)], { stdio: ["pipe", "pipe", "inherit"] });
    const lines = require("node:readline").createInterface({ input: child.stdout })[Symbol.asyncIterator]();
    const closed = require("node:events").once(child, "close");
    try {
        if ((await lines.next()).value !== "ready") throw Error("Sampler did not start");
    } catch (error) {
        child.stdin.end();
        await closed;
        throw error;
    }
    return async () => {
        child.stdin.end();
        const [status] = await closed;
        if (status !== 0) throw Error("Browser footprint sampler failed");
        const stats = JSON.parse((await lines.next()).value);
        if (!(stats.peak_processes > 1 && stats.samples > 1)) throw Error("Missing Chrome children");
        return stats;
    };
}

async function run(page, spec) {
    const [lang, name, trial] = spec.split(":");
    const el = id => page.locator("#" + id);
    await el("language").selectOption(lang);
    await page.waitForTimeout(300);
    const model = (await el("package").textContent()).trim().split("\n")[0].trim();
    const wav = name === "warmpt" ? path.join(output, "warmpt.wav")
        : name === "jfk" ? "tests/fixtures/jfk.wav" : path.join(KIT, name + ".wav");
    const audio_sha256 = sha(fs.readFileSync(wav));
    await page.evaluate(observeFile);
    const stop = await monitorChrome(page.context().browser());
    const power = () => process.env.FSCRIPT_FOOTPRINT
        ? require("node:child_process").execFileSync("pmset", ["-g", "batt"], { encoding: "utf8" }).split("'")[1]
        : undefined;
    const before = power();
    const started_utc = new Date().toISOString();
    let memory;
    try {
        await el("audio").setInputFiles(wav);
        await page.waitForFunction(() => window.instantTiming.wall_s || !document.querySelector("#problem").hidden,
            null, { timeout: 150000 });
    } finally {
        memory = await stop();
    }
    if (await el("problem").isVisible()) throw Error(await el("problem").innerText());
    const timing = await page.evaluate(() => window.instantTiming);
    const engine = await el("engine").innerText();
    if (engine !== "WebGPU") throw Error("Expected WebGPU, got " + engine);
    const modelTime = await el("modelTime").innerText();
    const factor = await el("factor").innerText();
    const [download] = await Promise.all([page.waitForEvent("download"), el("save").click()]);
    const exported = fs.readFileSync(await download.path(), "utf8");
    const text = exported.replace(/^\[\d+:\d{2}\] (?:Speaker \d+ — )?/gm, "").trim();
    if (!text) throw Error("Empty transcript");
    const stem = path.join(output, [lang, name, trial].join("-"));
    fs.writeFileSync(stem + ".export", exported);
    fs.writeFileSync(stem + ".txt", text);
    console.log(JSON.stringify({ lang, name, trial: Number(trial), started_utc, model, engine,
        modelTime, factor, ...timing, ...memory, power: before, power_end: power(),
        chrome: page.context().browser().version(), audio_sha256, text_sha256: sha(text) }));
    await el("again").click();
    await el("language").waitFor();
}

async function main() {
    const origin = new URL(INSTANT_URL);
    if (origin.hostname !== "127.0.0.1") throw Error("Serve Instant STT locally");
    if (sha(fs.readFileSync(PT_ARCHIVE)) !== "7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20") {
        throw Error("Unexpected Portuguese model");
    }
    const browser = await chromium.launch({ channel: "chrome", args: ["--mute-audio"] });
    try {
        const page = await browser.newPage({ locale: "en-US", serviceWorkers: "block",
            viewport: { width: 1360, height: 850 } });
        await page.route("**/*", route => {
            const request = route.request();
            const url = new URL(request.url());
            if (request.method() !== "GET") return route.abort();
            if (url.origin === origin.origin) return route.continue();
            if (url.pathname.endsWith("/en-es-it-pt.tzf.gz")) {
                return route.fulfill({ path: PT_ARCHIVE, contentType: "application/octet-stream",
                    headers: { "access-control-allow-origin": "*" } });
            }
            return route.abort();
        });
        await page.goto(INSTANT_URL);
        const status = page.locator("#modelStatus");
        await status.filter({ hasText: /MB|cache/i }).waitFor();
        const gpu = await page.evaluate(async () => {
            const a = await navigator.gpu.requestAdapter({ powerPreference: "high-performance" });
            return { vendor: a.info.vendor, architecture: a.info.architecture,
                half: a.features.has("shader-f16"), fallback: a.info.isFallbackAdapter };
        });
        console.error(browser.version(), gpu);
        if (gpu.fallback || !gpu.half) throw Error("Requires hardware WebGPU with shader-f16");
        if (!(await status.innerText()).includes("GigaAM")) {
            await page.reload();
            await status.filter({ hasText: /GigaAM/ }).waitFor();
        }
        for (const spec of [
            "en:jfk:0", "pt:warmpt:0",
            "en:ted:1", "pt:pt-5min:1", "pt:cozinha-de-pedra:1",
            "pt:cozinha-de-pedra:2", "en:ted:2", "pt:pt-5min:2",
            "pt:pt-5min:3", "pt:cozinha-de-pedra:3", "en:ted:3",
        ]) await run(page, spec);
    } finally {
        await browser.close();
    }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
