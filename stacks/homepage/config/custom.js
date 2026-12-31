/* Follow the device's light/dark preference (no manual toggle).
   Homepage reads localStorage["theme-mode"] on load; custom.js runs after hydration, so set the
   <html> class immediately (no flash) and, if the stored mode differs, store it and reload once. */
(function () {
  "use strict";
  var mq = window.matchMedia("(prefers-color-scheme: dark)");

  function apply(reload) {
    var want = mq.matches ? "dark" : "light";
    document.documentElement.classList.toggle("dark", want === "dark");
    document.documentElement.classList.toggle("light", want === "light");
    try {
      if (localStorage.getItem("theme-mode") !== want) {
        localStorage.setItem("theme-mode", want);
        if (reload && !sessionStorage.getItem("theme-synced")) {
          sessionStorage.setItem("theme-synced", "1");
          location.reload();
        }
      }
    } catch (e) {}
  }

  apply(true);
  var onChange = function () {
    try { sessionStorage.removeItem("theme-synced"); } catch (e) {}
    apply(true);
  };
  if (mq.addEventListener) mq.addEventListener("change", onChange);
  else if (mq.addListener) mq.addListener(onChange);
})();
