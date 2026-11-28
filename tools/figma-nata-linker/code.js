// NATA POS Auto Prototype Linker (Figma Plugin — plain JS, no build step)
// Uses Figma Plugin API: documentAccess "dynamic-page" & node.setReactionsAsync()

(async function main() {
  try {
    if (typeof figma.currentPage.loadAsync === "function") {
      await figma.currentPage.loadAsync();
    }

    // -----------------------------------------------------------------------
    // 1. Detect NATA screen frames (01_ .. 29_) on the active Figma page
    // -----------------------------------------------------------------------
    var EXPECTED_SCREENS = [];
    for (var n = 1; n <= 29; n++) {
      EXPECTED_SCREENS.push(n < 10 ? "0" + n : String(n));
    }

    /** @type {Object<string, FrameNode>} */
    var frameMap = {};

    function collectCandidateFrames(container) {
      var list = [];
      if (!container || !container.children) return list;
      for (var i = 0; i < container.children.length; i++) {
        var child = container.children[i];
        if (child.type === "FRAME" || child.type === "COMPONENT") {
          list.push(child);
        } else if (child.type === "SECTION") {
          // Also support frames organized inside Figma Sections
          list = list.concat(collectCandidateFrames(child));
        }
      }
      return list;
    }

    function extractScreenCode(name) {
      if (!name) return null;
      var trimmed = name.trim();
      // Primary: strict "01_" .. "29_" prefix
      var strictMatch = /^(\d{2})_/.exec(trimmed);
      if (strictMatch) return strictMatch[1];
      // Fallback: "01 — ..." or "01 - ..." or "01 ..."
      var looseMatch = /^(\d{2})(?:[\s\u2014\u2013-])/.exec(trimmed);
      if (looseMatch) return looseMatch[1];
      return null;
    }

    var candidateFrames = collectCandidateFrames(figma.currentPage);
    for (var i = 0; i < candidateFrames.length; i++) {
      var fr = candidateFrames[i];
      var code = extractScreenCode(fr.name);
      if (code && EXPECTED_SCREENS.indexOf(code) !== -1) {
        // Prefer exact "XX_" prefix if duplicates exist
        if (!frameMap[code] || /^(\d{2})_/.test(fr.name.trim())) {
          frameMap[code] = fr;
        }
      }
    }

    var missingFrames = [];
    for (var m = 0; m < EXPECTED_SCREENS.length; m++) {
      if (!frameMap[EXPECTED_SCREENS[m]]) {
        missingFrames.push(EXPECTED_SCREENS[m]);
      }
    }

    if (Object.keys(frameMap).length === 0) {
      figma.notify(
        "NATA Linker: Tidak ditemukan frame berawalan 01_..29_ di halaman aktif.",
        { error: true, timeout: 6000 }
      );
      figma.closePlugin();
      return;
    }

    // -----------------------------------------------------------------------
    // 2. Geometry & SceneNode Helpers
    // -----------------------------------------------------------------------
    var NON_CLICKABLE_CONTAINERS = {
      screen_root: true,
      top_header: true,
      bottom_navigation: true,
      status_bar: true,
      role_segmented: true,
      cashier_accounts: true,
      collapsible_camera_viewfinder: true,
      background: true,
      surface: true,
      device_frame: true,
      screenclip: true,
      bottom_nav_bg: true,
      status_bar_bg: true
    };

    function norm(str) {
      return (str || "").replace(/\s+/g, " ").trim().toLowerCase();
    }

    function getBox(node) {
      if (!node) return null;
      if (node.absoluteBoundingBox) return node.absoluteBoundingBox;
      if (
        typeof node.x === "number" &&
        typeof node.y === "number" &&
        typeof node.width === "number" &&
        typeof node.height === "number"
      ) {
        return { x: node.x, y: node.y, width: node.width, height: node.height };
      }
      return null;
    }

    function isPointInBox(px, py, box, pad) {
      var p = pad || 0;
      return (
        px >= box.x - p &&
        px <= box.x + box.width + p &&
        py >= box.y - p &&
        py <= box.y + box.height + p
      );
    }

    function isBoxInsideBox(inner, outer, pad) {
      var p = pad || 2;
      return (
        inner.x >= outer.x - p &&
        inner.y >= outer.y - p &&
        inner.x + inner.width <= outer.x + outer.width + p &&
        inner.y + inner.height <= outer.y + outer.height + p
      );
    }

    function isDescendantOf(node, ancestor) {
      var cur = node ? node.parent : null;
      while (cur) {
        if (cur === ancestor) return true;
        cur = cur.parent;
      }
      return false;
    }

    function findNamedNode(root, exactNameLower) {
      if (!root || typeof root.findOne !== "function") return null;
      return root.findOne(function (node) {
        return norm(node.name) === exactNameLower;
      });
    }

    function findAllTexts(container) {
      if (!container || typeof container.findAll !== "function") return [];
      return container.findAll(function (node) {
        return node.type === "TEXT";
      });
    }

    function findAllShapeRects(container) {
      if (!container || typeof container.findAll !== "function") return [];
      return container.findAll(function (node) {
        return (
          node.type === "RECTANGLE" ||
          node.type === "VECTOR" ||
          node.type === "FRAME"
        );
      });
    }

    function isForbiddenContainer(node, frame) {
      if (!node) return true;
      if (node === frame) return true;
      var lname = norm(node.name);
      if (NON_CLICKABLE_CONTAINERS[lname]) return true;
      var fbox = getBox(frame);
      var nbox = getBox(node);
      if (fbox && nbox) {
        // Reject full-screen backgrounds, backdrops, or giant wrapper containers
        if (nbox.width >= fbox.width * 0.96 && nbox.height >= fbox.height * 0.45) {
          return true;
        }
        // Reject full-width header/footer bar backgrounds
        if (nbox.width >= fbox.width * 0.96 && nbox.height <= 70) {
          var relY = nbox.y - fbox.y;
          if (relY <= 40 || relY >= fbox.height - 75) {
            return true;
          }
        }
      }
      return false;
    }

    /**
     * Find the smallest enclosing interactive rectangle around a reference node.
     */
    function findEnclosingRect(frame, refNode, opts) {
      var options = opts || {};
      var refBox = getBox(refNode);
      var fbox = getBox(frame);
      if (!refBox || !fbox) return null;

      var cx = refBox.x + refBox.width / 2;
      var cy = refBox.y + refBox.height / 2;
      var minW = options.minWidth || 24;
      var maxW = options.maxWidth || fbox.width * 0.95;
      var minH = options.minHeight || 18;
      var maxH = options.maxHeight || 165;

      var searchRoot = options.scope || frame;
      var rects = findAllShapeRects(searchRoot);
      var candidates = [];

      for (var i = 0; i < rects.length; i++) {
        var r = rects[i];
        if (r === refNode || isForbiddenContainer(r, frame)) continue;
        // Skip vector stroke paths inside icons
        if (r.type === "VECTOR" && (!r.fills || r.fills.length === 0)) continue;

        var rbox = getBox(r);
        if (!rbox) continue;
        if (
          rbox.width < minW ||
          rbox.width > maxW ||
          rbox.height < minH ||
          rbox.height > maxH
        ) {
          continue;
        }
        if (isPointInBox(cx, cy, rbox, 3)) {
          candidates.push({ node: r, box: rbox, area: rbox.width * rbox.height });
        }
      }

      if (candidates.length === 0) return null;
      candidates.sort(function (a, b) {
        return a.area - b.area;
      });

      // Avoid selecting a segmented-control outer container that holds an inner active pill
      if (options.avoidSegmentedWrapper) {
        var best = candidates[0];
        var containsInnerPill = false;
        for (var j = 0; j < rects.length; j++) {
          var inner = rects[j];
          if (inner === best.node || isForbiddenContainer(inner, frame)) continue;
          var ibox = getBox(inner);
          if (!ibox) continue;
          if (
            ibox.width >= 60 &&
            ibox.width <= best.box.width * 0.65 &&
            ibox.height >= 20 &&
            ibox.height < best.box.height &&
            isBoxInsideBox(ibox, best.box, 2)
          ) {
            containsInnerPill = true;
            break;
          }
        }
        if (containsInnerPill) {
          return null;
        }
      }

      return candidates[0].node;
    }

    /**
     * Resolve the cleanest single clickable Figma node (group, button rect, or text)
     * for a matched text layer so Prototype mode gets one clean wire and full hit area.
     */
    function resolveClickTarget(frame, textNode, opts) {
      var options = opts || {};
      if (!textNode) return null;

      // Special mode: prefer an outer product/transaction card rect enclosing the badge/text
      if (options.preferEnclosingCard) {
        var cardRect = findEnclosingRect(frame, textNode, {
          minWidth: options.cardMinWidth || 120,
          maxWidth: options.cardMaxWidth || 360,
          minHeight: options.cardMinHeight || 55,
          maxHeight: options.cardMaxHeight || 175
        });
        if (cardRect) return cardRect;
      }

      // 1. Check if textNode is inside a dedicated small button/tab GROUP (e.g. Nav_Tab_*, Seg_*, CTA group)
      var cur = textNode.parent;
      var bestGroup = null;
      while (cur && cur !== frame) {
        if (
          (cur.type === "GROUP" || cur.type === "FRAME") &&
          !isForbiddenContainer(cur, frame)
        ) {
          var gbox = getBox(cur);
          if (gbox && gbox.height <= 170 && gbox.width <= frame.width * 0.95) {
            bestGroup = cur;
            // Stop at the tightest immediate button/tab group
            break;
          }
        }
        cur = cur.parent;
      }
      if (bestGroup) return bestGroup;

      // 2. Otherwise find the smallest enclosing button/row RECTANGLE around the text
      var enclosingRect = findEnclosingRect(frame, textNode, {
        scope: options.scope || frame,
        avoidSegmentedWrapper: Boolean(options.avoidSegmentedWrapper)
      });
      if (enclosingRect) return enclosingRect;

      // 3. Fallback directly to the text node (e.g., "+ Katalog" link or inactive segmented tab text)
      return textNode;
    }

    // -----------------------------------------------------------------------
    // 3. Reaction Wiring Engine (async + idempotent via setReactionsAsync)
    // -----------------------------------------------------------------------
    var totalWired = 0;
    var wiredNodeIds = {};
    var logEntries = [];

    function buildNavigateReaction(destFrameId) {
      return {
        trigger: { type: "ON_CLICK" },
        actions: [
          {
            type: "NODE",
            destinationId: destFrameId,
            navigation: "NAVIGATE",
            transition: {
              type: "DISSOLVE",
              easing: { type: "EASE_OUT" },
              duration: 0.2
            },
            preserveScrollPosition: false
          }
        ]
      };
    }

    function buildBackReaction() {
      return {
        trigger: { type: "ON_CLICK" },
        actions: [{ type: "BACK" }]
      };
    }

    async function applyReaction(node, reaction, labelForLog) {
      if (!node || typeof node.setReactionsAsync !== "function") return false;
      if (wiredNodeIds[node.id]) return false;

      try {
        var existing = Array.isArray(node.reactions) ? node.reactions : [];
        // Preserve non-ON_CLICK reactions; replace any prior ON_CLICK so re-running is idempotent
        var preserved = [];
        for (var i = 0; i < existing.length; i++) {
          var r = existing[i];
          if (!r || !r.trigger || r.trigger.type !== "ON_CLICK") {
            preserved.push(r);
          }
        }
        preserved.push(reaction);
        await node.setReactionsAsync(preserved);
        wiredNodeIds[node.id] = true;
        totalWired += 1;
        logEntries.push(labelForLog);
        return true;
      } catch (err) {
        console.warn("NATA Linker gagal menyambung (" + labelForLog + "):", err);
        return false;
      }
    }

    async function linkNodeToScreen(srcCode, node, destCode, desc) {
      var destFrame = frameMap[destCode];
      if (!node || !destFrame) return false;
      // Figma prohibits NAVIGATE from a child node to its own ancestor top-level frame
      if (frameMap[srcCode] && destFrame.id === frameMap[srcCode].id) {
        return false;
      }
      return await applyReaction(
        node,
        buildNavigateReaction(destFrame.id),
        srcCode + " [" + desc + "] -> " + destCode
      );
    }

    /**
     * Find matching text nodes inside a scope and wire them to destCode.
     */
    async function linkByText(srcCode, matcher, destCode, opts) {
      var frame = frameMap[srcCode];
      if (!frame || !frameMap[destCode]) return 0;

      var options = opts || {};
      var scope = options.scope || frame;
      var excludeContainer = options.excludeContainer || null;
      var texts = findAllTexts(scope);
      var count = 0;

      for (var i = 0; i < texts.length; i++) {
        var t = texts[i];
        if (excludeContainer && isDescendantOf(t, excludeContainer)) continue;
        if (options.excludeContainers) {
          var skip = false;
          for (var e = 0; e < options.excludeContainers.length; e++) {
            if (options.excludeContainers[e] && isDescendantOf(t, options.excludeContainers[e])) {
              skip = true;
              break;
            }
          }
          if (skip) continue;
        }

        var content = norm(t.characters);
        var matched = false;
        if (typeof matcher === "function") {
          matched = Boolean(matcher(content, t));
        } else if (matcher instanceof RegExp) {
          matched = matcher.test(content);
        } else if (options.exact) {
          matched = content === norm(matcher);
        } else {
          matched = content.indexOf(norm(matcher)) !== -1;
        }

        if (!matched) continue;

        var targetNode = resolveClickTarget(frame, t, options);
        var ok = await linkNodeToScreen(
          srcCode,
          targetNode,
          destCode,
          options.label || t.characters
        );
        if (ok) {
          count += 1;
          if (!options.all) break;
        }
      }
      return count;
    }

    // -----------------------------------------------------------------------
    // 4. Universal Rules Across All Detected Frames
    //    (a) Bottom Navigation (and Tablet Rail on 28)
    //    (b) Top_Header Back button -> BACK
    // -----------------------------------------------------------------------
    var DEFAULT_NAV_MAP = {
      kasir: "03",
      barang: "11",
      transaksi: "15",
      profil: "20"
    };
    var KASIR_17_NAV_MAP = {
      kasir: "06",
      barang: "11",
      transaksi: "17"
    };

    var detectedCodes = Object.keys(frameMap).sort();

    for (var d = 0; d < detectedCodes.length; d++) {
      var srcCode = detectedCodes[d];
      var frame = frameMap[srcCode];
      var fbox = getBox(frame);

      // (a) Bottom Navigation
      var bottomNav = findNamedNode(frame, "bottom_navigation");
      var navMap = srcCode === "17" ? KASIR_17_NAV_MAP : DEFAULT_NAV_MAP;
      var navTexts = [];

      if (bottomNav) {
        navTexts = findAllTexts(bottomNav);
      } else if (fbox) {
        // Fallback: bottom strip (or left side rail on Tablet 28)
        navTexts = findAllTexts(frame).filter(function (t) {
          var tb = getBox(t);
          if (!tb) return false;
          var label = norm(t.characters);
          if (!navMap[label]) return false;
          if (srcCode === "28") {
            return tb.x - fbox.x < 80;
          }
          return tb.y - fbox.y >= fbox.height - 70;
        });
      }

      for (var nt = 0; nt < navTexts.length; nt++) {
        var navTextNode = navTexts[nt];
        var tabKey = norm(navTextNode.characters);
        var destNavCode = navMap[tabKey];
        if (!destNavCode || !frameMap[destNavCode]) continue;
        if (destNavCode === srcCode) continue; // Active tab (self-nav prohibited in Figma)

        var tabTarget = resolveClickTarget(frame, navTextNode, {
          scope: bottomNav || frame
        });
        await linkNodeToScreen(srcCode, tabTarget, destNavCode, "BottomNav:" + tabKey);
      }

      // (b) Tombol Back (panah kiri di Top_Header) -> BACK
      var topHeader = findNamedNode(frame, "top_header");
      if (topHeader) {
        var backIcon = findNamedNode(topHeader, "header_polished_back");
        var backTarget = null;

        if (backIcon) {
          // Prefer the 32x32 rounded square button rect behind the chevron
          backTarget =
            findEnclosingRect(frame, backIcon, {
              scope: topHeader,
              minWidth: 24,
              maxWidth: 46,
              minHeight: 24,
              maxHeight: 46
            }) || backIcon;
        } else if (fbox) {
          // Fallback for unpolished SVG: left square rect in Top_Header containing a chevron vector
          var hdrRects = findAllShapeRects(topHeader);
          var hdrVectors = topHeader.findAll(function (node) {
            return node.type === "VECTOR" || node.type === "LINE";
          });
          for (var hr = 0; hr < hdrRects.length; hr++) {
            var cand = hdrRects[hr];
            var cb = getBox(cand);
            if (!cb) continue;
            var relX = cb.x - fbox.x;
            if (
              relX >= 4 &&
              relX <= 36 &&
              cb.width >= 24 &&
              cb.width <= 44 &&
              cb.height >= 24 &&
              cb.height <= 44
            ) {
              // Confirm a chevron path sits inside this square
              var hasChevron = false;
              for (var hv = 0; hv < hdrVectors.length; hv++) {
                var vb = getBox(hdrVectors[hv]);
                if (
                  vb &&
                  vb.width <= 20 &&
                  vb.height <= 20 &&
                  isPointInBox(vb.x + vb.width / 2, vb.y + vb.height / 2, cb, 2)
                ) {
                  hasChevron = true;
                  break;
                }
              }
              if (hasChevron) {
                backTarget = cand;
                break;
              }
            }
          }
        }

        if (backTarget) {
          await applyReaction(backTarget, buildBackReaction(), srcCode + " [Back] -> BACK");
        }
      }
    }

    // -----------------------------------------------------------------------
    // 5. Screen-Specific Prototype Flow Mappings
    // -----------------------------------------------------------------------

    // Frame 01: tombol/area masuk PIN -> 03 (Master) atau 06 (Kasir)
    if (frameMap["01"]) {
      var f01 = frameMap["01"];
      // Tab/tombol Master -> 03
      var segMaster = findNamedNode(f01, "seg_master");
      if (segMaster) {
        await linkNodeToScreen("01", segMaster, "03", "Master");
      } else {
        await linkByText("01", "master", "03", { exact: true, label: "Master" });
      }

      // Tab/tombol Kasir -> 06
      var segKasir = findNamedNode(f01, "seg_kasir_active");
      if (segKasir) {
        await linkNodeToScreen("01", segKasir, "06", "Kasir");
      } else {
        await linkByText("01", "kasir", "06", { exact: true, label: "Kasir" });
      }

      // Area masuk PIN (PIN_Entry & Keypad) -> 06 (mode Kasir aktif) atau fallback 03
      var pinDest = frameMap["06"] ? "06" : "03";
      var pinEntry = findNamedNode(f01, "pin_entry");
      var keypad = findNamedNode(f01, "keypad");
      if (pinEntry) {
        await linkNodeToScreen("01", pinEntry, pinDest, "PIN_Entry");
      } else {
        await linkByText("01", "masukkan pin", pinDest, { label: "Masukkan PIN" });
      }
      if (keypad) {
        await linkNodeToScreen("01", keypad, pinDest, "Keypad PIN");
      }
    }

    // Frame 03: Search bar -> 04, kartu "3 Satuan" -> 05, tombol Scan -> 06, tombol "Checkout" -> 07
    if (frameMap["03"]) {
      var f03 = frameMap["03"];
      var hdr03 = findNamedNode(f03, "top_header");
      var nav03 = findNamedNode(f03, "bottom_navigation");

      // Search bar -> 04
      await linkByText("03", "cari produk", "04", {
        excludeContainers: [hdr03, nav03],
        label: "Search Bar"
      });

      // Kartu "3 Satuan" -> 05 (connect all cards tagged "3 Satuan")
      await linkByText("03", "3 satuan", "05", {
        all: true,
        preferEnclosingCard: true,
        cardMinWidth: 140,
        cardMaxWidth: 200,
        cardMinHeight: 110,
        cardMaxHeight: 170,
        excludeContainers: [hdr03, nav03],
        label: "Kartu 3 Satuan"
      });

      // Tombol Scan -> 06 (polished Icon_Scan_Barcode group OR unpolished '⊞' text)
      var scanIcon = findNamedNode(f03, "icon_scan_barcode");
      var scanTarget = null;
      if (scanIcon) {
        var sp = scanIcon.parent;
        if (sp && (sp.type === "GROUP" || sp.type === "FRAME") && !isForbiddenContainer(sp, f03)) {
          scanTarget = sp;
        } else {
          scanTarget =
            findEnclosingRect(f03, scanIcon, {
              minWidth: 32,
              maxWidth: 60,
              minHeight: 32,
              maxHeight: 56
            }) || scanIcon;
        }
      }
      if (scanTarget) {
        await linkNodeToScreen("03", scanTarget, "06", "Tombol Scan");
      } else {
        await linkByText("03", "\u229e", "06", { exact: true, label: "Tombol Scan" });
      }

      // Tombol "Checkout" -> 07
      await linkByText("03", "checkout", "07", {
        excludeContainers: [hdr03, nav03],
        label: "Checkout"
      });
    }

    // Frame 05: "Tambah ke Keranjang" -> 03
    if (frameMap["05"]) {
      await linkByText("05", "tambah ke keranjang", "03", { label: "Tambah ke Keranjang" });
    }

    // Frame 06: "Selesai & Cetak Struk" -> 10, "+ Katalog" -> 03
    if (frameMap["06"]) {
      var nav06 = findNamedNode(frameMap["06"], "bottom_navigation");
      await linkByText("06", "selesai & cetak struk", "10", {
        excludeContainer: nav06,
        label: "Selesai & Cetak Struk"
      });
      await linkByText("06", "+ katalog", "03", {
        excludeContainer: nav06,
        label: "+ Katalog"
      });
    }

    // Frame 07: "QRIS" -> 08, "Kasbon" -> 09, "Proses Pembayaran" -> 10
    if (frameMap["07"]) {
      await linkByText("07", "qris", "08", { exact: true, label: "QRIS" });
      await linkByText("07", "kasbon", "09", { exact: true, label: "Kasbon" });
      await linkByText("07", "proses pembayaran", "10", { label: "Proses Pembayaran" });
    }

    // Frame 08: "Tandai Sudah Dibayar" -> 10, "Ganti Metode" -> 07
    if (frameMap["08"]) {
      await linkByText("08", "tandai sudah dibayar", "10", { label: "Tandai Sudah Dibayar" });
      await linkByText("08", "ganti metode", "07", { label: "Ganti Metode" });
    }

    // Frame 09: "Catat ke Buku Kasbon" -> 10
    if (frameMap["09"]) {
      await linkByText("09", "catat ke buku kasbon", "10", { label: "Catat ke Buku Kasbon" });
    }

    // Frame 10: "Transaksi Baru" -> 03
    if (frameMap["10"]) {
      await linkByText("10", "transaksi baru", "03", { label: "Transaksi Baru" });
    }

    // Frame 11: "+ Barang" -> 12, "Retur" -> 13, "Lihat" (banner stok tipis) -> 14
    if (frameMap["11"]) {
      var f11 = frameMap["11"];
      var hdr11 = findNamedNode(f11, "top_header");
      var nav11 = findNamedNode(f11, "bottom_navigation");

      // "+ Barang" (in polished SVG, Top_Header has Plus vector icon + text "Barang"; unpolished has "+ Barang")
      await linkByText(
        "11",
        function (txt) {
          return txt === "+ barang" || txt === "barang";
        },
        "12",
        { scope: hdr11 || f11, excludeContainer: nav11, label: "+ Barang" }
      );

      // "Retur" in Top_Header -> 13
      await linkByText("11", "retur", "13", {
        scope: hdr11 || f11,
        excludeContainer: nav11,
        label: "Retur"
      });

      // "Lihat" (banner stok tipis) -> 14
      await linkByText("11", "lihat", "14", {
        exact: true,
        excludeContainers: [hdr11, nav11],
        label: "Lihat"
      });
    }

    // Frame 15: tab "Kasbon" -> 18, kartu transaksi pertama -> 16
    if (frameMap["15"]) {
      var f15 = frameMap["15"];
      var hdr15 = findNamedNode(f15, "top_header");
      var nav15 = findNamedNode(f15, "bottom_navigation");

      await linkByText("15", "kasbon", "18", {
        exact: true,
        avoidSegmentedWrapper: true,
        excludeContainers: [hdr15, nav15],
        label: "Tab Kasbon"
      });

      // Kartu transaksi pertama (e.g. "NATA-00125") -> 16
      await linkByText("15", /^nata-\d+/i, "16", {
        preferEnclosingCard: true,
        cardMinWidth: 280,
        cardMaxWidth: 360,
        cardMinHeight: 50,
        cardMaxHeight: 90,
        excludeContainers: [hdr15, nav15],
        label: "Kartu Transaksi Pertama"
      });
    }

    // Frame 18: tab "Riwayat" -> 15, tombol "Bayar" -> 19
    if (frameMap["18"]) {
      var f18 = frameMap["18"];
      var hdr18 = findNamedNode(f18, "top_header");
      var nav18 = findNamedNode(f18, "bottom_navigation");

      await linkByText("18", "riwayat", "15", {
        exact: true,
        avoidSegmentedWrapper: true,
        excludeContainers: [hdr18, nav18],
        label: "Tab Riwayat"
      });

      await linkByText("18", "bayar", "19", {
        exact: true,
        all: true,
        excludeContainers: [hdr18, nav18],
        label: "Bayar"
      });
    }

    // Frame 20: menu pengaturan Master
    if (frameMap["20"]) {
      var f20 = frameMap["20"];
      var hdr20 = findNamedNode(f20, "top_header");
      var nav20 = findNamedNode(f20, "bottom_navigation");
      var ex20 = [hdr20, nav20];

      await linkByText("20", "upgrade pro", "27", { excludeContainers: ex20, label: "Upgrade Pro" });
      await linkByText("20", "akun toko", "21", { excludeContainers: ex20, label: "Akun Toko" });
      await linkByText("20", "akun kasir", "22", { excludeContainers: ex20, label: "Akun Kasir" });
      await linkByText("20", "koneksi scanner", "24", { excludeContainers: ex20, label: "Koneksi Scanner" });
      await linkByText("20", "template struk", "25", { excludeContainers: ex20, label: "Template Struk" });
      await linkByText("20", "laporan laba/rugi", "26", { excludeContainers: ex20, label: "Laporan Laba/Rugi" });
      await linkByText("20", "ganti shift", "01", { excludeContainers: ex20, label: "Ganti Shift" });
    }

    // Frame 22: "+ Kasir" -> 23
    if (frameMap["22"]) {
      var f22 = frameMap["22"];
      var hdr22 = findNamedNode(f22, "top_header");
      await linkByText(
        "22",
        function (txt) {
          return txt === "+ kasir" || txt === "kasir";
        },
        "23",
        { scope: hdr22 || f22, label: "+ Kasir" }
      );
    }

    // Frame 27: "Aktifkan Plan Pro" -> 02
    if (frameMap["27"]) {
      await linkByText("27", "aktifkan plan pro", "02", { label: "Aktifkan Plan Pro" });
    }

    // -----------------------------------------------------------------------
    // 6. Report Results & Close Plugin
    // -----------------------------------------------------------------------
    var foundCount = Object.keys(frameMap).length;
    console.log("NATA Linker selesai. Total koneksi:", totalWired);
    console.log("Daftar koneksi:", logEntries);

    var summary =
      "NATA Linker: " +
      totalWired +
      " koneksi prototype berhasil disambungkan (" +
      foundCount +
      "/29 frame ditemukan).";

    if (missingFrames.length > 0) {
      summary += " Frame tidak ditemukan: " + missingFrames.join(", ");
    }

    figma.notify(summary, { timeout: 7000 });
    figma.closePlugin();
  } catch (err) {
    console.error("NATA Linker error:", err);
    figma.notify(
      "NATA Linker error: " + (err && err.message ? err.message : String(err)),
      { error: true, timeout: 6000 }
    );
    figma.closePlugin();
  }
})();
