#include "StageRenderer.hpp"

#include <GLES3/gl32.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/rule/windowRule/WindowRuleApplicator.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowEffectsController.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/Shader.hpp>
#include <hyprland/src/render/pass/SurfacePassElement.hpp>
#include <hyprland/src/render/transformer/Transformer.hpp>
#include <hyprland/src/render/transformer/TransformerList.hpp>
#include <memory>
#include <vector>

namespace MacNux {

using Clock = std::chrono::steady_clock;
using namespace Render::GL;

namespace {

constexpr float STAGE_ANIM_MS = 520.0f;
constexpr float HOLD_MS       = 380.0f;

// Critically-damped spring solver (stiffness = 300, damping = 28, mass = 1)
float springEval(float elapsedSec) {
    if (elapsedSec <= 0.0f)
        return 0.0f;
    constexpr float k    = 300.0f;
    constexpr float c    = 28.0f;
    constexpr float m    = 1.0f;
    const float     w0   = std::sqrt(k / m);
    const float     zeta = c / (2.0f * std::sqrt(k * m));
    const float     wd   = w0 * std::sqrt(std::max(0.0f, 1.0f - zeta * zeta));
    const float     env  = std::exp(-zeta * w0 * elapsedSec);
    const float     val  = 1.0f - env * (std::cos(wd * elapsedSec) + (zeta * w0 / std::max(wd, 1e-4f)) * std::sin(wd * elapsedSec));
    return std::clamp(val, 0.0f, 1.0f);
}

const char* VERT_SRC = R"glsl(#version 300 es
precision highp float;
layout(location = 0) in vec2 pos;
layout(location = 1) in vec2 texcoord;
uniform mat3 proj;
out vec2 v_uv;
void main() {
    gl_Position = vec4((proj * vec3(pos, 1.0)).xy, 0.0, 1.0);
    v_uv = texcoord;
}
)glsl";

const char* FRAG_SRC = R"glsl(#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D tex;
uniform vec4 u_outBox;   // canvas x,y,w,h in monitor pixels
uniform vec4 u_inBox;    // input texture box x,y,w,h in monitor pixels
uniform vec4 u_dstBox;   // interpolated card rect in monitor pixels
uniform float u_tilt;    // 0..1 tilt factor (rotateY perspective foreshortening)
uniform float u_alpha;   // opacity
uniform float u_radius;  // corner radius in pixels
out vec4 fragColor;

float roundedBoxSDF(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    // Pixel position in monitor space (top-down matching Hyprland Shaders.hpp)
    vec2 monPx = u_outBox.xy + v_uv * u_outBox.zw;

    // Normalized position inside dstBox [0..1]
    vec2 local = (monPx - u_dstBox.xy) / max(u_dstBox.zw, vec2(1.0));

    // Subtle tele-perspective (FOV=28deg, rotateY=+15deg -> left edge ~10% taller than right edge)
    float persp = 1.0 - u_tilt * 0.10 * (local.x - 0.5);
    float cy = 0.5 + (local.y - 0.5) / max(persp, 0.65);

    if (local.x < 0.0 || local.x > 1.0 || cy < 0.0 || cy > 1.0) {
        fragColor = vec4(0.0);
        return;
    }

    // Rounded corners SDF + soft ambient drop shadow + 1px translucent inner rim
    vec2 cardCenter = vec2(0.5, 0.5);
    vec2 halfSize = u_dstBox.zw * 0.5;
    vec2 p = (vec2(local.x, cy) - cardCenter) * u_dstBox.zw;
    float d = roundedBoxSDF(p, halfSize, u_radius);

    // Soft ambient shadow outside card edge (rgba(0,0,0,0.55), offset ~6,10)
    if (d > 1.0) {
        float shadow = exp(-max(d - 1.0, 0.0) * 0.11) * 0.55 * u_alpha * u_tilt;
        fragColor = vec4(0.0, 0.0, 0.0, shadow);
        return;
    }

    float aa = 1.0 - smoothstep(-1.0, 1.0, d);
    if (aa <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    // Sample window framebuffer
    vec2 srcPx = u_inBox.xy + vec2(local.x, cy) * u_inBox.zw;
    vec2 texUv = (srcPx - u_inBox.xy) / max(u_inBox.zw, vec2(1.0));
    vec4 c = texture(tex, texUv);

    // 1px translucent inner rim highlight
    float rimMask = smoothstep(-2.2, -0.8, d) * (1.0 - smoothstep(-0.8, 0.2, d));
    c.rgb = mix(c.rgb, vec3(1.0), rimMask * 0.18 * u_tilt);

    c *= aa * u_alpha;
    fragColor = c;
}
)glsl";

SP<CShader> s_shader;
GLint       s_uOutBox = -1, s_uInBox = -1, s_uDstBox = -1, s_uTilt = -1, s_uAlpha = -1, s_uRadius = -1;
bool        s_shaderAttempted = false;

const char* WOBBLY_FRAG = R"glsl(#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D tex;
uniform vec4 u_outBox;   // expanded canvas x,y,w,h in monitor pixels
uniform vec4 u_inBox;    // input texture box x,y,w,h in monitor pixels
uniform vec2 u_bend;     // elastic lag offset in pixels (x, y)
uniform float u_pad;     // expansion padding in pixels
out vec4 fragColor;

void main() {
    vec2 monPx = u_outBox.xy + v_uv * u_outBox.zw;
    vec2 local = (monPx - u_inBox.xy) / max(u_inBox.zw, vec2(1.0));

    // Quadratic curve: top edge follows cursor tightly, bottom trails elastically
    float curve = local.y * local.y;
    vec2 bendPx = u_bend * curve;
    // Slight vertical squash/stretch along horizontal drag
    float tiltY = (local.x - 0.5) * (-u_bend.x * 0.28);
    vec2 srcPx = monPx - bendPx - vec2(0.0, tiltY);

    vec2 texUv = (srcPx - u_inBox.xy) / max(u_inBox.zw, vec2(1.0));
    vec2 edge = min(texUv, 1.0 - texUv);
    float pxDist = min(edge.x * u_inBox.z, edge.y * u_inBox.w);
    float aa = smoothstep(-0.75, 0.75, pxDist);
    if (aa <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 c = texture(tex, clamp(texUv, 0.0, 1.0));
    fragColor = c * aa;
}
)glsl";

SP<CShader> s_wobblyShader;
GLint       s_wuOutBox = -1, s_wuInBox = -1, s_wuBend = -1, s_wuPad = -1;
bool        s_wobblyShaderAttempted = false;

void ensureShader() {
    if (s_shaderAttempted)
        return;
    s_shaderAttempted = true;
    auto sh           = makeShared<CShader>();
    if (!sh->createProgram(VERT_SRC, FRAG_SRC, true, true))
        return;
    s_shader  = sh;
    s_uOutBox = glGetUniformLocation(sh->program(), "u_outBox");
    s_uInBox  = glGetUniformLocation(sh->program(), "u_inBox");
    s_uDstBox = glGetUniformLocation(sh->program(), "u_dstBox");
    s_uTilt   = glGetUniformLocation(sh->program(), "u_tilt");
    s_uAlpha  = glGetUniformLocation(sh->program(), "u_alpha");
    s_uRadius = glGetUniformLocation(sh->program(), "u_radius");
}

void ensureWobblyShader() {
    if (s_wobblyShaderAttempted)
        return;
    s_wobblyShaderAttempted = true;
    auto sh                 = makeShared<CShader>();
    if (!sh->createProgram(VERT_SRC, WOBBLY_FRAG, true, true))
        return;
    s_wobblyShader = sh;
    s_wuOutBox     = glGetUniformLocation(sh->program(), "u_outBox");
    s_wuInBox      = glGetUniformLocation(sh->program(), "u_inBox");
    s_wuBend       = glGetUniformLocation(sh->program(), "u_bend");
    s_wuPad        = glGetUniformLocation(sh->program(), "u_pad");
}

GLuint fbId(const SP<Render::IFramebuffer>& fb) {
    auto* glfb = dynamic_cast<Render::GL::CGLFramebuffer*>(fb.get());
    return glfb ? glfb->getFBID() : 0;
}

class CStageFlyTransformer : public Render::IWindowTransformer {
  public:
    CStageFlyTransformer(PHLWINDOWREF win, bool flyingOut, const CBox& stripSlotGlobal, bool desktopReveal = false)
        : m_window(win), m_flyingOut(flyingOut), m_desktopReveal(desktopReveal), m_stripSlot(stripSlotGlobal), m_start(Clock::now()) {}

    void restart(bool flyingOut, const CBox& stripSlotGlobal) {
        m_flyingOut = flyingOut;
        m_stripSlot = stripSlotGlobal;
        m_start     = Clock::now();
        m_detached  = false;
    }

    float progress() const {
        float ms = std::chrono::duration<float, std::milli>(Clock::now() - m_start).count();
        if (ms >= STAGE_ANIM_MS)
            return 1.0f;
        return springEval((ms / STAGE_ANIM_MS) * 0.36f);
    }

    int  priority() const override { return 55; }
    bool active() const override { return !m_detached; }
    bool blocksDirectScanout() const override { return true; }
    void preWindowRender(Render::CRenderContext&, CSurfacePassElement::SRenderData* pRenderData) override {
        if (pRenderData) {
            pRenderData->blur     = false;
            pRenderData->decorate = false;
        }
    }

    CBox coveredGlobal(const PHLMONITOR& mon) const {
        CBox cur = m_lastBox.empty() ? m_stripSlot : m_lastBox;
        CBox out = cur.copy();
        out.x = std::min(cur.x, m_stripSlot.x);
        out.y = std::min(cur.y, m_stripSlot.y);
        double r = std::max(cur.x + cur.w, m_stripSlot.x + m_stripSlot.w);
        double b = std::max(cur.y + cur.h, m_stripSlot.y + m_stripSlot.h);
        out.w    = r - out.x;
        out.h    = b - out.y;
        if (mon)
            out.expand(24.0);
        return out;
    }

    CBox transformedExtents(const CBox& currentBox) const override {
        const auto w = m_window.lock();
        if (!w)
            return currentBox;
        const auto mon = w->m_monitor.lock();
        if (!mon)
            return currentBox;
        CBox localSlot = m_stripSlot.copy().translate(-mon->m_position);
        CBox out       = currentBox.copy();
        out.x          = std::min(currentBox.x, localSlot.x);
        out.y          = std::min(currentBox.y, localSlot.y);
        double r       = std::max(currentBox.x + currentBox.w, localSlot.x + localSlot.w);
        double b       = std::max(currentBox.y + currentBox.h, localSlot.y + localSlot.h);
        out.w          = r - out.x;
        out.h          = b - out.y;
        return out.expand(20.0);
    }

    Render::SWindowTransformBuffer transform(Render::CRenderContext& ctx, const Render::SWindowTransformBuffer& in,
                                             const Render::SWindowTransformContext& context) override {
        ensureShader();
        const auto mon = context.monitor.lock();
        if (!in.framebuffer || !in.framebuffer->getTexture() || !mon || !s_shader)
            return in;

        m_lastBox = context.currentBox.copy().translate(mon->m_position);

        const float scale  = mon->m_scale;
        const CBox  canvas = Render::pixelBoxForLogical(context.outputBox.copy().expand(1.0 / scale), scale);
        if (canvas.empty())
            return in;

        const auto out = g_pHyprRenderer->getWorkBuffer(ctx, canvas.size());
        if (!out || out == in.framebuffer)
            return {.framebuffer = in.framebuffer, .box = in.box, .success = false};

        const float p = progress();
        const float k = m_flyingOut ? p : (1.0f - p); // 0 = center, 1 = strip slot / revealed

        const CBox fullPx = context.currentBox.copy().scale(scale);
        CBox       dstPx;
        float      tiltOut  = k;
        float      alphaOut = 1.0f;

        if (m_desktopReveal) {
            const float s = 1.0f + 0.05f * k;
            const double dw = fullPx.w * s;
            const double dh = fullPx.h * s;
            dstPx.x = fullPx.x - (dw - fullPx.w) * 0.5;
            dstPx.y = fullPx.y - (dh - fullPx.h) * 0.5;
            dstPx.w = dw;
            dstPx.h = dh;
            tiltOut = 0.0f;
            alphaOut = m_holding ? 0.0f : (1.0f - k);
        } else {
            const CBox slotPx = m_stripSlot.copy().translate(-mon->m_position).scale(scale);
            dstPx.x = fullPx.x + (slotPx.x - fullPx.x) * k;
            dstPx.y = fullPx.y + (slotPx.y - fullPx.y) * k;
            dstPx.w = fullPx.w + (slotPx.w - fullPx.w) * k;
            dstPx.h = fullPx.h + (slotPx.h - fullPx.h) * k;

            if (m_holding) {
                alphaOut = 0.0f;
            } else if (m_flyingOut) {
                alphaOut = k > 0.95f ? std::max(0.0f, 1.0f - (k - 0.95f) / 0.05f) : 1.0f;
            } else {
                alphaOut = std::min(1.0f, p / 0.05f);
            }
        }

        const Vector2D texSize = in.framebuffer->getTexture()->m_size;
        static constexpr std::array<float, 9> FULLSCREEN_PROJ = {
            2.0f, 0.0f, 0.0f,
            0.0f, 2.0f, 0.0f,
           -1.0f,-1.0f, 1.0f,
        };

        Render::GL::CFramebufferBindingGuard bindings{g_pHyprRenderer->glBackend()};
        auto                                 state = ctx.saveDrawState();

        g_pHyprRenderer->blend(false);
        g_pHyprOpenGL->setCapStatus(GL_SCISSOR_TEST, false);
        if (glIsEnabled(GL_SCISSOR_TEST))
            glDisable(GL_SCISSOR_TEST);
        if (glIsEnabled(GL_STENCIL_TEST))
            glDisable(GL_STENCIL_TEST);

        glBindFramebuffer(GL_FRAMEBUFFER, fbId(out));
        g_pHyprOpenGL->setViewport(0, 0, static_cast<int>(canvas.w), static_cast<int>(canvas.h));

        auto sh = g_pHyprOpenGL->useShader(s_shader);
        sh->setUniformMatrix3fv(SHADER_PROJ, 1, GL_FALSE, FULLSCREEN_PROJ);
        sh->setUniformInt(SHADER_TEX, 0);
        glUniform4f(s_uOutBox, static_cast<float>(canvas.x), static_cast<float>(canvas.y), static_cast<float>(canvas.w), static_cast<float>(canvas.h));
        glUniform4f(s_uInBox, static_cast<float>(in.box.x), static_cast<float>(in.box.y), static_cast<float>(texSize.x), static_cast<float>(texSize.y));
        glUniform4f(s_uDstBox, static_cast<float>(dstPx.x), static_cast<float>(dstPx.y), static_cast<float>(dstPx.w), static_cast<float>(dstPx.h));
        glUniform1f(s_uTilt, tiltOut);
        glUniform1f(s_uAlpha, alphaOut);
        glUniform1f(s_uRadius, 12.0f * scale);

        g_pHyprOpenGL->setActiveTexture(GL_TEXTURE0);
        in.framebuffer->getTexture()->bind();
        glBindVertexArray(sh->getUniformLocation(SHADER_SHADER_VAO));
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        glBindVertexArray(0);
        g_pHyprRenderer->blend(true);

        return {.framebuffer = out, .box = canvas, .success = true};
    }

    PHLWINDOWREF m_window;
    bool         m_flyingOut     = true;
    bool         m_desktopReveal = false;
    CBox         m_stripSlot;
    CBox         m_lastBox;
    Clock::time_point m_start;
    bool         m_holding  = false;
    bool         m_detached = false;
};

struct SStageAnim {
    PHLWINDOWREF                   window;
    CStageFlyTransformer*          transformer = nullptr;
    bool                           flyingOut   = false;
    bool                           holding     = false;
    SP<CEventLoopTimer>            timer;
    std::function<void(PHLWINDOW)> onComplete;
};

class CWobblyDragTransformer : public Render::IWindowTransformer {
  public:
    explicit CWobblyDragTransformer(PHLWINDOWREF win) : m_window(win), m_lastStep(Clock::now()) {}

    int  priority() const override { return 45; }
    bool active() const override { return !m_detached; }
    bool blocksDirectScanout() const override { return true; }
    void preWindowRender(Render::CRenderContext&, CSurfacePassElement::SRenderData* pRenderData) override {
        if (pRenderData) {
            pRenderData->blur     = false;
            pRenderData->decorate = false;
        }
    }

    void stepSpring() {
        auto  now = Clock::now();
        float dt  = std::clamp(std::chrono::duration<float>(now - m_lastStep).count(), 0.001f, 0.033f);
        m_lastStep = now;

        constexpr float k = 240.0f;
        constexpr float c = 16.0f;

        float ax = -k * m_bendX - c * m_velX;
        float ay = -k * m_bendY - c * m_velY;
        m_velX += ax * dt;
        m_velY += ay * dt;
        m_bendX = std::clamp(m_bendX + m_velX * dt, -22.0f, 22.0f);
        m_bendY = std::clamp(m_bendY + m_velY * dt, -16.0f, 16.0f);

        if (!m_dragging && std::abs(m_bendX) < 0.15f && std::abs(m_bendY) < 0.15f &&
            std::abs(m_velX) < 1.0f && std::abs(m_velY) < 1.0f) {
            m_done = true;
        }
    }

    CBox transformedExtents(const CBox& currentBox) const override {
        return currentBox.copy().expand(24.0);
    }

    Render::SWindowTransformBuffer transform(Render::CRenderContext& ctx, const Render::SWindowTransformBuffer& in,
                                             const Render::SWindowTransformContext& context) override {
        ensureWobblyShader();
        const auto mon = context.monitor.lock();
        if (!in.framebuffer || !in.framebuffer->getTexture() || !mon || !s_wobblyShader)
            return in;

        const float scale  = mon->m_scale;
        const float padPx  = 24.0f * scale;
        const CBox  canvas = Render::pixelBoxForLogical(context.outputBox.copy().expand(24.0), scale);
        if (canvas.empty())
            return in;

        const auto out = g_pHyprRenderer->getWorkBuffer(ctx, canvas.size());
        if (!out || out == in.framebuffer)
            return {.framebuffer = in.framebuffer, .box = in.box, .success = false};

        const Vector2D texSize = in.framebuffer->getTexture()->m_size;
        static constexpr std::array<float, 9> FULLSCREEN_PROJ = {
            2.0f, 0.0f, 0.0f,
            0.0f, 2.0f, 0.0f,
           -1.0f,-1.0f, 1.0f,
        };

        Render::GL::CFramebufferBindingGuard bindings{g_pHyprRenderer->glBackend()};
        auto                                 state = ctx.saveDrawState();

        g_pHyprRenderer->blend(false);
        g_pHyprOpenGL->setCapStatus(GL_SCISSOR_TEST, false);
        if (glIsEnabled(GL_SCISSOR_TEST))
            glDisable(GL_SCISSOR_TEST);
        if (glIsEnabled(GL_STENCIL_TEST))
            glDisable(GL_STENCIL_TEST);

        glBindFramebuffer(GL_FRAMEBUFFER, fbId(out));
        g_pHyprOpenGL->setViewport(0, 0, static_cast<int>(canvas.w), static_cast<int>(canvas.h));

        auto sh = g_pHyprOpenGL->useShader(s_wobblyShader);
        sh->setUniformMatrix3fv(SHADER_PROJ, 1, GL_FALSE, FULLSCREEN_PROJ);
        sh->setUniformInt(SHADER_TEX, 0);
        glUniform4f(s_wuOutBox, static_cast<float>(canvas.x), static_cast<float>(canvas.y), static_cast<float>(canvas.w), static_cast<float>(canvas.h));
        glUniform4f(s_wuInBox, static_cast<float>(in.box.x), static_cast<float>(in.box.y), static_cast<float>(texSize.x), static_cast<float>(texSize.y));
        glUniform2f(s_wuBend, m_bendX * scale, m_bendY * scale);
        glUniform1f(s_wuPad, padPx);

        g_pHyprOpenGL->setActiveTexture(GL_TEXTURE0);
        in.framebuffer->getTexture()->bind();
        glBindVertexArray(sh->getUniformLocation(SHADER_SHADER_VAO));
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        glBindVertexArray(0);
        g_pHyprRenderer->blend(true);

        return {.framebuffer = out, .box = canvas, .success = true};
    }

    PHLWINDOWREF      m_window;
    Clock::time_point m_lastStep;
    Vector2D          m_lastMouse{};
    float             m_bendX    = 0.0f;
    float             m_bendY    = 0.0f;
    float             m_velX     = 0.0f;
    float             m_velY     = 0.0f;
    bool              m_dragging = true;
    bool              m_done     = false;
    bool              m_detached = false;
};

struct SWobblyState {
    PHLWINDOWREF            window;
    CWobblyDragTransformer* transformer = nullptr;
};

std::vector<SWobblyState> s_wobbly;
SP<CEventLoopTimer>       s_wobblyTimer;

void armWobblyTick() {
    if (s_wobbly.empty() || !g_pEventLoopManager)
        return;
    if (!s_wobblyTimer) {
        s_wobblyTimer = makeShared<CEventLoopTimer>(std::chrono::milliseconds(8), [](SP<CEventLoopTimer> t, void*) {
            for (auto it = s_wobbly.begin(); it != s_wobbly.end();) {
                auto w = it->window.lock();
                if (!w || !w->mapped() || !it->transformer) {
                    it = s_wobbly.erase(it);
                    continue;
                }
                it->transformer->stepSpring();
                g_pHyprRenderer->damageWindow(w);
                if (auto mon = w->m_monitor.lock()) {
                    CBox dmg = w->getFullWindowBoundingBox().expand(28.0);
                    g_pHyprRenderer->damageBox(dmg);
                }
                if (it->transformer->m_done) {
                    it->transformer->m_detached = true;
                    w->effects().transformers()->removeInactive();
                    g_pHyprRenderer->damageWindow(w);
                    it = s_wobbly.erase(it);
                } else {
                    ++it;
                }
            }
            if (!s_wobbly.empty())
                t->updateTimeout(std::chrono::milliseconds(8));
        }, nullptr);
        g_pEventLoopManager->addTimer(s_wobblyTimer);
    } else {
        s_wobblyTimer->updateTimeout(std::chrono::milliseconds(8));
    }
}

std::vector<SStageAnim> s_anims;
SP<CEventLoopTimer>     s_tickTimer;

void suppressBlurShadow(const PHLWINDOW& win) {
    if (!win || !win->m_ruleApplicator)
        return;
    win->m_ruleApplicator->noBlur().set(true, Desktop::Types::PRIORITY_SET_PROP);
    win->m_ruleApplicator->noShadow().set(true, Desktop::Types::PRIORITY_SET_PROP);
    win->m_ruleApplicator->decorate().set(false, Desktop::Types::PRIORITY_SET_PROP);
}

void restoreBlurShadow(const PHLWINDOW& win) {
    if (!win || !win->m_ruleApplicator)
        return;
    win->m_ruleApplicator->noBlur().unset(Desktop::Types::PRIORITY_SET_PROP);
    win->m_ruleApplicator->noShadow().unset(Desktop::Types::PRIORITY_SET_PROP);
    win->m_ruleApplicator->decorate().unset(Desktop::Types::PRIORITY_SET_PROP);
}

void cancelWobblyFor(const PHLWINDOW& win) {
    if (!win)
        return;
    for (auto it = s_wobbly.begin(); it != s_wobbly.end();) {
        if (it->window.lock() == win) {
            if (it->transformer)
                it->transformer->m_detached = true;
            win->effects().transformers()->removeInactive();
            it = s_wobbly.erase(it);
        } else {
            ++it;
        }
    }
}

void armTick() {
    if (s_anims.empty() || !g_pEventLoopManager)
        return;
    if (!s_tickTimer) {
        s_tickTimer = makeShared<CEventLoopTimer>(std::chrono::milliseconds(8), [](SP<CEventLoopTimer> t, void*) {
            for (const auto& a : s_anims) {
                if (auto w = a.window.lock()) {
                    if (auto mon = w->m_monitor.lock())
                        g_pHyprRenderer->damageBox(a.transformer->coveredGlobal(mon));
                }
            }
            if (!s_anims.empty())
                t->updateTimeout(std::chrono::milliseconds(8));
        }, nullptr);
        g_pEventLoopManager->addTimer(s_tickTimer);
    } else {
        s_tickTimer->updateTimeout(std::chrono::milliseconds(8));
    }
}

void finishAnim(CStageFlyTransformer* raw) {
    auto it = std::find_if(s_anims.begin(), s_anims.end(), [raw](const SStageAnim& a) { return a.transformer == raw; });
    if (it == s_anims.end())
        return;

    auto win = it->window.lock();
    if (!win) {
        if (it->timer && g_pEventLoopManager)
            g_pEventLoopManager->removeTimer(it->timer);
        s_anims.erase(it);
        return;
    }

    if (it->flyingOut) {
        win->alpha()[Desktop::View::WINDOW_ALPHA_FADE]->setValueAndWarp(0.0f);
        auto cb = std::move(it->onComplete);
        it->onComplete = nullptr;
        if (cb)
            cb(win);
    }

    if (raw)
        raw->m_detached = true;
    win->effects().transformers()->removeInactive();
    restoreBlurShadow(win);
    if (!it->flyingOut)
        win->alpha()[Desktop::View::WINDOW_ALPHA_FADE]->setValueAndWarp(1.0f);
    g_pHyprRenderer->damageWindow(win);
    if (auto mon = win->m_monitor.lock())
        g_pHyprRenderer->damageMonitor(mon);
    if (it->timer && g_pEventLoopManager)
        g_pEventLoopManager->removeTimer(it->timer);
    s_anims.erase(it);
}

void startAnim(const PHLWINDOW& win, bool flyingOut, const CBox& stripSlotGlobal, std::function<void(PHLWINDOW)> onComplete, bool desktopReveal = false) {
    if (!win || !g_pEventLoopManager)
        return;

    // Cancel any existing stage anim or wobbly drag on this window
    CStageRenderer::cancelFor(win);
    cancelWobblyFor(win);
    suppressBlurShadow(win);
    if (!flyingOut)
        win->alpha()[Desktop::View::WINDOW_ALPHA_FADE]->setValueAndWarp(1.0f);

    auto& transformers = win->effects().transformers();
    auto* raw          = transformers->emplace<CStageFlyTransformer>(PHLWINDOWREF{win}, flyingOut, stripSlotGlobal, desktopReveal);
    raw->m_lastBox     = win->getFullWindowBoundingBox();

    SStageAnim anim;
    anim.window      = win;
    anim.transformer = raw;
    anim.flyingOut   = flyingOut;
    anim.onComplete  = std::move(onComplete);
    anim.timer       = makeShared<CEventLoopTimer>(std::chrono::milliseconds(static_cast<int>(STAGE_ANIM_MS) + 16),
                                                   [raw](SP<CEventLoopTimer>, void*) { finishAnim(raw); }, nullptr);
    g_pEventLoopManager->addTimer(anim.timer);
    s_anims.emplace_back(std::move(anim));

    if (auto mon = win->m_monitor.lock())
        g_pHyprRenderer->damageBox(raw->coveredGlobal(mon));
    armTick();
}

} // namespace

void CStageRenderer::init() {
    ensureShader();
}

void CStageRenderer::shutdown() {
    for (auto& a : s_anims) {
        if (a.transformer)
            a.transformer->m_detached = true;
        if (auto w = a.window.lock()) {
            w->effects().transformers()->removeInactive();
            restoreBlurShadow(w);
            g_pHyprRenderer->damageWindow(w);
        }
        if (a.timer) {
            a.timer->cancel();
            if (g_pEventLoopManager)
                g_pEventLoopManager->removeTimer(a.timer);
        }
    }
    s_anims.clear();
    if (s_tickTimer) {
        s_tickTimer->cancel();
        if (g_pEventLoopManager)
            g_pEventLoopManager->removeTimer(s_tickTimer);
        s_tickTimer.reset();
    }
    for (auto& ws : s_wobbly) {
        if (ws.transformer)
            ws.transformer->m_detached = true;
        if (auto w = ws.window.lock()) {
            w->effects().transformers()->removeInactive();
            g_pHyprRenderer->damageWindow(w);
        }
    }
    s_wobbly.clear();
    if (s_wobblyTimer) {
        s_wobblyTimer->cancel();
        if (g_pEventLoopManager)
            g_pEventLoopManager->removeTimer(s_wobblyTimer);
        s_wobblyTimer.reset();
    }
    s_shader.reset();
    s_shaderAttempted = false;
    s_wobblyShader.reset();
    s_wobblyShaderAttempted = false;
}

void CStageRenderer::flyOutToStrip(PHLWINDOW window, const CBox& stripSlotGlobal, std::function<void(PHLWINDOW)> onComplete) {
    startAnim(window, true, stripSlotGlobal, std::move(onComplete));
}

void CStageRenderer::flyInFromStrip(PHLWINDOW window, const CBox& stripSlotGlobal) {
    startAnim(window, false, stripSlotGlobal, nullptr, false);
}

void CStageRenderer::flyDesktopReveal(PHLWINDOW window, bool hiding, std::function<void(PHLWINDOW)> onComplete) {
    if (!window)
        return;
    startAnim(window, hiding, window->getFullWindowBoundingBox(), std::move(onComplete), true);
}

void CStageRenderer::cancelFor(PHLWINDOW window) {
    if (!window)
        return;
    cancelWobblyFor(window);
    restoreBlurShadow(window);
    for (auto it = s_anims.begin(); it != s_anims.end();) {
        if (it->window.lock() == window) {
            if (it->transformer)
                it->transformer->m_detached = true;
            window->effects().transformers()->removeInactive();
            g_pHyprRenderer->damageWindow(window);
            if (it->timer) {
                it->timer->cancel();
                if (g_pEventLoopManager)
                    g_pEventLoopManager->removeTimer(it->timer);
            }
            it = s_anims.erase(it);
        } else {
            ++it;
        }
    }
}

void CStageRenderer::flushAndCancelFor(PHLWINDOW window) {
    if (!window)
        return;
    cancelWobblyFor(window);
    restoreBlurShadow(window);
    std::vector<std::function<void(PHLWINDOW)>> pending;
    for (auto it = s_anims.begin(); it != s_anims.end();) {
        if (it->window.lock() == window) {
            if (it->transformer)
                it->transformer->m_detached = true;
            window->effects().transformers()->removeInactive();
            g_pHyprRenderer->damageWindow(window);
            if (it->timer)
                it->timer->cancel();
            if (it->onComplete)
                pending.push_back(std::move(it->onComplete));
            it = s_anims.erase(it);
        } else {
            ++it;
        }
    }
    for (auto& cb : pending)
        cb(window);
}

void CStageRenderer::startWobblyDrag(PHLWINDOW window, const Vector2D& mousePos) {
    if (!window || !g_pEventLoopManager)
        return;
    for (auto& ws : s_wobbly) {
        if (ws.window.lock() == window && ws.transformer) {
            ws.transformer->m_dragging  = true;
            ws.transformer->m_done      = false;
            ws.transformer->m_lastMouse = mousePos;
            armWobblyTick();
            return;
        }
    }
    auto& transformers   = window->effects().transformers();
    auto* raw            = transformers->emplace<CWobblyDragTransformer>(PHLWINDOWREF{window});
    raw->m_lastMouse     = mousePos;
    raw->m_dragging      = true;
    SWobblyState st;
    st.window      = window;
    st.transformer = raw;
    s_wobbly.emplace_back(std::move(st));
    armWobblyTick();
}

void CStageRenderer::updateWobblyDrag(PHLWINDOW window, const Vector2D& mousePos) {
    if (!window)
        return;
    for (auto& ws : s_wobbly) {
        if (ws.window.lock() == window && ws.transformer) {
            Vector2D delta              = mousePos - ws.transformer->m_lastMouse;
            ws.transformer->m_lastMouse = mousePos;
            ws.transformer->m_bendX     = std::clamp(ws.transformer->m_bendX - static_cast<float>(delta.x) * 0.42f, -22.0f, 22.0f);
            ws.transformer->m_bendY     = std::clamp(ws.transformer->m_bendY - static_cast<float>(delta.y) * 0.30f, -16.0f, 16.0f);
            ws.transformer->m_dragging  = true;
            ws.transformer->m_done      = false;
            armWobblyTick();
            return;
        }
    }
    startWobblyDrag(window, mousePos);
}

void CStageRenderer::endWobblyDrag(PHLWINDOW window) {
    if (!window)
        return;
    for (auto& ws : s_wobbly) {
        if (ws.window.lock() == window && ws.transformer) {
            ws.transformer->m_dragging = false;
            armWobblyTick();
            return;
        }
    }
}

} // namespace MacNux
