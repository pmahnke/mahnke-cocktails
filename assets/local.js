document.addEventListener("DOMContentLoaded", function () {
  /* ==========================================================================
     1. Recipe Measurement Scaling
     ========================================================================== */
  const scaleLinks = document.querySelectorAll(".menu a[data-target]");
  if (scaleLinks.length > 0) {
    scaleLinks.forEach(function (link) {
      link.addEventListener("click", function (e) {
        e.preventDefault();
        const targetClass = this.getAttribute("data-target");

        // Toggle active menu link state
        scaleLinks.forEach((l) => l.classList.remove("active"));
        this.classList.add("active");

        // Toggle matching measurement spans
        const allSpans = document.querySelectorAll(".onex, .onehalfx, .twox, .threex");
        allSpans.forEach((span) => span.classList.remove("active"));

        const targetSpans = document.querySelectorAll("." + targetClass);
        targetSpans.forEach((span) => span.classList.add("active"));
      });
    });
  }

  /* ==========================================================================
     2. Wake Lock API (Keep Screen Awake at the Bar)
     ========================================================================== */
  const wakeLockBtn = document.getElementById("toggleWakeLock");
  let wakeLock = null;
  let wantAwake = false; // what the person asked for; the browser drops the lock whenever the page is hidden

  async function acquireWakeLock() {
    try {
      wakeLock = await navigator.wakeLock.request("screen");
      wakeLockBtn.textContent = "Keep Awake: ON";
      wakeLockBtn.classList.add("active");
      wakeLock.addEventListener("release", () => {
        wakeLock = null;
        wakeLockBtn.textContent = "Stop Sleep";
        wakeLockBtn.classList.remove("active");
      });
    } catch (err) {
      console.warn("Wake Lock error:", err);
    }
  }

  if (wakeLockBtn && "wakeLock" in navigator) {
    wakeLockBtn.addEventListener("click", async function (e) {
      e.preventDefault();
      if (!wakeLock) {
        wantAwake = true;
        await acquireWakeLock();
      } else {
        wantAwake = false;
        await wakeLock.release();
        wakeLock = null;
      }
    });
    // Installed app: you switch away to reply to a message, then come back to the recipe. Take the lock again.
    document.addEventListener("visibilitychange", function () {
      if (document.visibilityState === "visible" && wantAwake && !wakeLock) acquireWakeLock();
    });
  } else if (wakeLockBtn) {
    // Hide or disable if browser doesn't support the API
    wakeLockBtn.style.display = "none";
  }

  /* ==========================================================================
     3. Microfeedback Widget
     ========================================================================== */
  const btnMade = document.getElementById("btn-made");
  const btnShare = document.getElementById("btn-share");
  const btnSubmit = document.getElementById("btn-feedback-submit");
  const expandedBox = document.getElementById("feedback-expanded");
  const statusMsg = document.getElementById("feedback-status");
  const widget = document.getElementById("feedback-widget");

  // "I Made This" toggle
  if (btnMade && expandedBox) {
    btnMade.addEventListener("click", function () {
      if (expandedBox.style.display === "none" || expandedBox.style.display === "") {
        expandedBox.style.display = "block";
        btnMade.classList.add("active");
      } else {
        expandedBox.style.display = "none";
        btnMade.classList.remove("active");
      }
    });
  }

  // Record a "shared" row in the feedback sheet (recipe + action only). Failures are ignored:
  // sharing must never break because the sheet is unreachable.
  function logShare() {
    try {
      if (typeof FEEDBACK_ENDPOINT === "undefined" || !FEEDBACK_ENDPOINT || !widget) return;
      const params = new URLSearchParams();
      params.append("recipe", widget.getAttribute("data-recipe") || "");
      params.append("action", "shared");
      fetch(FEEDBACK_ENDPOINT, {
        method: "POST",
        mode: "no-cors",
        keepalive: true,
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: params.toString(),
      }).catch(function () {});
    } catch (e) {}
  }

  // Web Share API with resilient clipboard and legacy fallbacks
  if (btnShare) {
    btnShare.addEventListener("click", async function (e) {
      e.preventDefault();

      const shareData = {
        title: document.title,
        url: window.location.href,
      };

      const indicateCopied = () => {
        logShare();
        const origText = btnShare.textContent;
        btnShare.textContent = "✓ Copied!";
        setTimeout(() => {
          btnShare.textContent = origText;
        }, 2000);
      };

      // 1. Mobile & Web Share API (HTTPS or localhost)
      if (navigator.share && navigator.canShare && navigator.canShare(shareData)) {
        try {
          await navigator.share(shareData);
          logShare();
          return;
        } catch (err) {
          if (err.name === "AbortError") return; // User closed sheet
        }
      }

      // 2. Modern Clipboard API (Requires HTTPS or localhost)
      if (navigator.clipboard && window.isSecureContext) {
        try {
          await navigator.clipboard.writeText(window.location.href);
          indicateCopied();
          return;
        } catch (err) {
          console.warn("Async clipboard failed, attempting fallback:", err);
        }
      }

      // 3. Resilient Fallback (Works on non-HTTPS, local IPs, and older browsers)
      try {
        const dummyInput = document.createElement("input");
        dummyInput.style.position = "fixed";
        dummyInput.style.top = "-9999px";
        dummyInput.style.left = "-9999px";
        dummyInput.value = window.location.href;
        document.body.appendChild(dummyInput);
        dummyInput.focus();
        dummyInput.select();
        const successful = document.execCommand("copy");
        document.body.removeChild(dummyInput);

        if (successful) {
          indicateCopied();
        } else {
          window.prompt("Copy link to clipboard:", window.location.href);
        }
      } catch (fallbackErr) {
        window.prompt("Copy link to clipboard:", window.location.href);
      }
    });
  }

  // Feedback Submission Handler
  // FEEDBACK_ENDPOINT is the Google Apps Script web app that appends each submission to the feedback sheet.
  // It takes a form-encoded POST (recipe, action, rating, tags, notes). Browsers hide its reply (no-cors),
  // so a send with no network error is treated as success.
  // While it is empty the widget says feedback isn't switched on, instead of pretending to send.
  const FEEDBACK_ENDPOINT = "https://script.google.com/macros/s/AKfycbxJElnRhN4Kc7SfGX4FnrQJGp-0KMccgTqPomHD8pEG3eUMBvGcq4p6d6AdU_qnzwNabw/exec";

  if (btnSubmit && widget) {
    btnSubmit.addEventListener("click", async function () {
      const recipeSlug = widget.getAttribute("data-recipe") || "";
      const selectedRating = document.querySelector('input[name="star_rating"]:checked');
      const selectedTags = Array.from(document.querySelectorAll('input[name="tag"]:checked')).map(
        (el) => el.value
      );
      const notes = document.getElementById("feedback-notes") ? document.getElementById("feedback-notes").value : "";

      const payload = {
        recipe: recipeSlug,
        rating: selectedRating ? selectedRating.value : null,
        tags: selectedTags,
        notes: notes,
      };

      const showStatus = (message, ok) => {
        if (!statusMsg) return;
        statusMsg.textContent = message;
        statusMsg.style.color = ok ? "#2e7d32" : "#b71c1c";
        statusMsg.style.display = "block";
      };

      if (!FEEDBACK_ENDPOINT) {
        showStatus("Feedback isn't switched on yet, sorry!", false);
        return;
      }

      btnSubmit.disabled = true;
      try {
        const params = new URLSearchParams();
        params.append("recipe", payload.recipe);
        params.append("action", "made");
        if (payload.rating) params.append("rating", payload.rating);
        if (payload.tags.length) params.append("tags", payload.tags.join(", "));
        if (payload.notes) params.append("notes", payload.notes.slice(0, 1000));

        await fetch(FEEDBACK_ENDPOINT, {
          method: "POST",
          mode: "no-cors",
          headers: { "Content-Type": "application/x-www-form-urlencoded" },
          body: params.toString(),
        });

        showStatus("Cheers! Thanks for the feedback.", true);
        if (expandedBox) {
          expandedBox.style.display = "none";
        }
      } catch (err) {
        console.warn("Feedback failed:", err);
        showStatus("Sorry, that didn't send. Please try again.", false);
      } finally {
        btnSubmit.disabled = false;
      }
    });
  }
});

/* ==========================================================================
   4. Global Helper: YouTube Embed Toggle
   ========================================================================== */
function toggleDiv() {
  const yt = document.getElementById("youtube");
  if (yt) {
    yt.style.display = yt.style.display === "none" || yt.style.display === "" ? "block" : "none";
  }
}