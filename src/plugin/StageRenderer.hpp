#pragma once

#include <functional>
#include <hyprland/src/defines.hpp>
#include <hyprland/src/desktop/DesktopTypes.hpp>

namespace MacNux {

class CStageRenderer {
  public:
    static void init();
    static void shutdown();

    // Animate window flying from center stage into left-strip slot (280ms macSpring),
    // then invoke onComplete (e.g. park into special:stage_N).
    static void flyOutToStrip(PHLWINDOW window, const CBox& stripSlotGlobal, std::function<void(PHLWINDOW)> onComplete);

    // Animate window flying from left-strip slot to center stage (320ms macSpring).
    static void flyInFromStrip(PHLWINDOW window, const CBox& stripSlotGlobal);

    // Slide window smoothly outward/inward for Desktop Click Reveal.
    static void flyDesktopReveal(PHLWINDOW window, bool hiding, std::function<void(PHLWINDOW)> onComplete = nullptr);

    // Immediately detach any active stage transformer on a window.
    static void cancelFor(PHLWINDOW window);

    // Detach any active stage transformer and immediately execute its pending onComplete callback.
    static void flushAndCancelFor(PHLWINDOW window);

    // Elastic / wobbly window drag deformation (macOS-style inertia bend on drag).
    static void startWobblyDrag(PHLWINDOW window, const Vector2D& mousePos);
    static void updateWobblyDrag(PHLWINDOW window, const Vector2D& mousePos);
    static void endWobblyDrag(PHLWINDOW window);
};

} // namespace MacNux
