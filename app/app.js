/* EU bank lookup: search public EBA + GLEIF data by name or LEI. No dependencies. */
(function () {
  "use strict";

  var COUNTRIES = {
    AT: "Austria", BE: "Belgium", BG: "Bulgaria", CY: "Cyprus", CZ: "Czechia", DE: "Germany", DK: "Denmark",
    EE: "Estonia", ES: "Spain", FI: "Finland", FR: "France", GR: "Greece", HR: "Croatia", HU: "Hungary",
    IE: "Ireland", IS: "Iceland", IT: "Italy", LI: "Liechtenstein", LT: "Lithuania", LU: "Luxembourg",
    LV: "Latvia", MT: "Malta", NL: "Netherlands", NO: "Norway", PL: "Poland", PT: "Portugal", RO: "Romania",
    SE: "Sweden", SI: "Slovenia", SK: "Slovakia", GB: "United Kingdom", US: "United States", CH: "Switzerland"
  };
  var EBA_PDF = "https://www.eba.europa.eu/assets/TE2025/Banks_individuals_results/883401/";
  var GLEIF_RECORD = "https://search.gleif.org/#/record/";

  var KPIS = [
    { key: "cet1_ratio", label: "CET1 ratio", fmt: pct, primary: true },
    { key: "tier1_ratio", label: "Tier 1 ratio", fmt: pct },
    { key: "total_capital_ratio", label: "Total capital ratio", fmt: pct },
    { key: "leverage_ratio", label: "Leverage ratio", fmt: pct },
    { key: "trea_eur_mn", label: "Risk exposure (TREA)", fmt: eur },
    { key: "total_assets_eur_mn", label: "Total assets", fmt: eur },
    { key: "profit_or_loss_eur_mn", label: "Profit or loss, YTD", fmt: eur }
  ];
  var TABLE_ROWS = KPIS.slice(0, 4).concat([{ key: "cet1_ratio_fully_loaded", label: "CET1 ratio, fully loaded", fmt: pct }]).concat(KPIS.slice(4));

  var $ = function (id) { return document.getElementById(id); };
  var input = $("q"), list = $("suggestions"), statusEl = $("status");
  var DATA = null, INDEX = [], byLei = {}, active = -1, matches = [], cet1Stats = null;

  function esc(s) {
    return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }
  function norm(s) {
    return String(s || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
  }
  function pct(v) { return v == null ? "–" : (v * 100).toFixed(1) + "%"; }
  function eur(v) {
    if (v == null) return "–";
    var a = Math.abs(v);
    if (a >= 1000) return "€" + (v / 1000).toLocaleString("en", { maximumFractionDigits: 1, minimumFractionDigits: 1 }) + " bn";
    return "€" + v.toLocaleString("en", { maximumFractionDigits: 0 }) + " mn";
  }
  function money(v, cur) {
    if (v == null) return "–";
    var sym = cur === "EUR" ? "€" : (cur ? cur + " " : "");
    var a = Math.abs(v);
    if (a >= 1000) return sym + (v / 1000).toLocaleString("en", { maximumFractionDigits: 1, minimumFractionDigits: 1 }) + " bn";
    return sym + v.toLocaleString("en", { maximumFractionDigits: 0 }) + " mn";
  }
  var AR_ROWS = [
    { key: "total_assets", label: "Total assets", strong: true },
    { key: "cash_central_banks", label: "Cash and central bank balances" },
    { key: "loans_banks", label: "Loans and advances to banks" },
    { key: "loans_customers", label: "Loans and advances to customers" },
    { key: "total_liabilities", label: "Total liabilities", strong: true },
    { key: "deposits_banks", label: "Deposits from banks" },
    { key: "deposits_customers", label: "Deposits from customers" },
    { key: "total_equity", label: "Total equity", strong: true },
    { key: "equity_owners", label: "of which owners of the parent" },
    { key: "profit_loss", label: "Profit or loss for the year", strong: true }
  ];

  function annualReport(bank) {
    var ar = bank.annual_report;
    if (!ar) {
      return '<div class="annual"><h3 class="heading-md block-title">Annual report balance sheet (IFRS)</h3>' +
        '<p class="note-inline">No ESEF annual report found for this LEI. Only issuers listed on an EU regulated market have to file one, so unlisted and many state-owned banks have none.</p></div>';
    }
    var c = ar.current, p = ar.prior, cur = ar.currency;
    var rows = AR_ROWS.filter(function (r) { return c[r.key] != null || p[r.key] != null; }).map(function (r) {
      var ch = (c[r.key] != null && p[r.key]) ? (c[r.key] / p[r.key] - 1) * 100 : null;
      return "<tr" + (r.strong ? ' class="strong"' : "") + "><td>" + esc(r.label) + '</td><td class="data">' + esc(money(c[r.key], cur)) +
        '</td><td class="data">' + esc(money(p[r.key], cur)) + '</td><td class="data">' +
        (ch == null ? "–" : '<span class="' + (ch >= 0 ? "delta-up" : "delta-down") + '">' + (ch >= 0 ? "+" : "") + ch.toFixed(1) + "%</span>") + "</td></tr>";
    }).join("");
    var checks = [];
    if (c.total_assets != null && c.total_liabilities != null && c.total_equity != null) {
      var gap = c.total_assets - c.total_liabilities - c.total_equity;
      var ok = Math.abs(gap) <= 0.005 * Math.abs(c.total_assets);
      checks.push('<li class="chip ' + (ok ? "chip--ok" : "chip--warn") + '">Assets = liabilities + equity ' + (ok ? "✓" : "differs by " + money(gap, cur)) + "</li>");
    }
    var eba = bank.periods.filter(function (x) { return x.date === ar.fiscal_year_end; })[0];
    if (eba && eba.total_assets_eur_mn != null && c.total_assets != null && cur === "EUR") {
      var diff = (c.total_assets / eba.total_assets_eur_mn - 1) * 100;
      checks.push('<li class="chip ' + (Math.abs(diff) <= 15 ? "chip--ok" : "chip--warn") + '">vs EBA total assets ' + (diff >= 0 ? "+" : "") + diff.toFixed(1) + "%</li>");
    }
    return '<div class="annual"><h3 class="heading-md block-title">Annual report balance sheet (IFRS)</h3>' +
      '<p class="caption">Consolidated statement of financial position from the ESEF annual financial report, fiscal year ending ' + esc(day(ar.fiscal_year_end)) +
      ". Amounts in " + esc(cur || "reporting currency") + ".</p>" +
      (checks.length ? '<ul class="chips checks">' + checks.join("") + "</ul>" : "") +
      '<div class="table-wrap"><table><thead><tr><th>Item</th><th>' + esc(day(ar.fiscal_year_end)) + "</th><th>" + esc(day(ar.prior_year_end)) + "</th><th>Change</th></tr></thead><tbody>" +
      rows + "</tbody></table></div>" +
      '<p class="caption">Source: ESEF filing via filings.xbrl.org. Items a bank tags with its own extension concepts instead of the standard IFRS ones are not shown. ' +
      "Annual report figures use the accounting scope of consolidation, EBA figures the prudential scope, so totals can differ." +
      (ar.viewer_url ? ' <a href="' + esc(ar.viewer_url) + '">Open the annual report</a>.' : "") + "</p></div>";
  }

  function day(iso) {
    if (!iso) return "–";
    var d = new Date(iso + "T00:00:00Z");
    return d.toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" });
  }
  function country(code) { return COUNTRIES[code] || code || "–"; }
  function latest(bank) { return bank.periods.length ? bank.periods[bank.periods.length - 1] : {}; }

  // ---------- data ----------
  fetch("data/banks.json", { cache: "no-cache" })
    .then(function (r) { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(init)
    .catch(function () { statusEl.textContent = "The data could not be loaded. Please try again later."; });

  function init(data) {
    DATA = data;
    data.banks.forEach(function (b) {
      byLei[b.lei] = b;
      INDEX.push({ bank: b, key: norm(b.name) + " " + b.lei.toLowerCase() });
    });
    var dates = data.meta.eba_reference_dates || [];
    var last = dates[dates.length - 1];
    var values = data.banks.map(function (b) {
      var p = b.periods.filter(function (x) { return x.date === last; })[0];
      return p && p.cet1_ratio;
    }).filter(function (v) { return typeof v === "number"; }).sort(function (a, b) { return a - b; });
    cet1Stats = { date: last, values: values, median: values.length ? values[Math.floor(values.length / 2)] : null };

    $("facts").innerHTML =
      fact("Banks", data.banks.length) +
      fact("Latest EBA date", day(last)) +
      fact("GLEIF as of", day(data.meta.gleif_publish_date)) +
      (data.meta.esef_bank_count ? fact("With annual report", data.meta.esef_bank_count) : "");
    if (dates.length) $("about-dates").textContent = day(dates[0]) + " to " + day(last);
    $("about-gleif").textContent = day(data.meta.gleif_publish_date);
    statusEl.textContent = data.banks.length + " banks from the EBA 2025 Transparency Exercise. Data built " + day(data.meta.built_at) + ".";

    var fromHash = decodeURIComponent(location.hash.slice(1));
    if (byLei[fromHash]) show(byLei[fromHash], false);
  }
  function fact(label, value) {
    return '<div class="fact"><dt class="label">' + esc(label) + '</dt><dd class="data-lg">' + esc(value) + "</dd></div>";
  }

  // ---------- search ----------
  function search(q) {
    var n = norm(q);
    if (!n) return [];
    var words = n.split(" ");
    return INDEX.filter(function (e) {
      return words.every(function (w) { return e.key.indexOf(w) !== -1; });
    }).sort(function (a, b) {
      return (a.key.indexOf(n) === 0 ? 0 : 1) - (b.key.indexOf(n) === 0 ? 0 : 1) || a.key.localeCompare(b.key);
    }).slice(0, 8).map(function (e) { return e.bank; });
  }
  function renderSuggestions() {
    if (!input.value.trim() || !DATA) { list.hidden = true; input.setAttribute("aria-expanded", "false"); return; }
    list.innerHTML = matches.length
      ? matches.map(function (b, i) {
          return '<li role="option" id="opt-' + i + '" data-i="' + i + '" aria-selected="' + (i === active) + '">' +
            "<span>" + esc(b.name) + '</span><span class="data">' + esc(b.nsa) + " · " + esc(b.lei.slice(0, 8)) + "…</span></li>";
        }).join("")
      : '<li class="empty">No bank in the EBA sample matches. Try part of the name or the LEI.</li>';
    list.hidden = false;
    input.setAttribute("aria-expanded", "true");
    input.setAttribute("aria-activedescendant", active >= 0 ? "opt-" + active : "");
  }
  input.addEventListener("input", function () { matches = search(input.value); active = matches.length ? 0 : -1; renderSuggestions(); });
  input.addEventListener("keydown", function (e) {
    if (list.hidden) return;
    if (e.key === "ArrowDown") { active = Math.min(active + 1, matches.length - 1); renderSuggestions(); e.preventDefault(); }
    else if (e.key === "ArrowUp") { active = Math.max(active - 1, 0); renderSuggestions(); e.preventDefault(); }
    else if (e.key === "Enter" && matches[active]) { show(matches[active], true); e.preventDefault(); }
    else if (e.key === "Escape") { list.hidden = true; }
  });
  list.addEventListener("mousedown", function (e) {
    var li = e.target.closest("li[data-i]");
    if (li) { show(matches[+li.dataset.i], true); e.preventDefault(); }
  });
  document.addEventListener("click", function (e) { if (!e.target.closest(".search")) list.hidden = true; });
  window.addEventListener("hashchange", function () {
    var b = byLei[decodeURIComponent(location.hash.slice(1))];
    if (b) show(b, false);
  });

  // ---------- result ----------
  function show(bank, scroll) {
    list.hidden = true;
    input.value = bank.name;
    if (location.hash.slice(1) !== bank.lei) history.replaceState(null, "", "#" + bank.lei);
    var p = latest(bank), first = bank.periods[0] || {};
    var lapsed = bank.status && bank.status !== "ISSUED";
    var html = "";

    html += '<div class="bank-head">' +
      '<p class="eyebrow">' + esc(country(bank.nsa)) + " · supervised in " + esc(bank.nsa) + "</p>" +
      "<h2>" + esc(bank.name) + "</h2>" +
      '<ul class="chips">' +
        '<li class="chip">LEI ' + esc(bank.lei) + "</li>" +
        (bank.status ? '<li class="chip ' + (lapsed ? "chip--warn" : "chip--ok") + '">LEI ' + esc(bank.status) + "</li>" : "") +
        (bank.city ? '<li class="chip">' + esc(bank.city) + ", " + esc(bank.country) + "</li>" : "") +
        (bank.legal_form ? '<li class="chip">Legal form ' + esc(bank.legal_form) + "</li>" : "") +
      "</ul>" +
      '<div class="verify">' +
        '<a class="btn" href="' + EBA_PDF + esc(bank.nsa) + "_" + esc(bank.lei) + '_TR_2025.pdf">EBA bank report (PDF)</a>' +
        '<a class="btn" href="' + GLEIF_RECORD + esc(bank.lei) + '">GLEIF record</a>' +
      "</div></div>";

    html += '<div class="kpis">' + KPIS.map(function (k) {
      var v = p[k.key], v0 = first[k.key], note = "";
      if (k.key === "cet1_ratio" && cet1Stats && cet1Stats.median != null) note = "EU sample median " + pct(cet1Stats.median);
      else if (k.key === "profit_or_loss_eur_mn" && p.pl_quarters) note = p.pl_quarters + " quarter" + (p.pl_quarters > 1 ? "s" : "") + " of the year";
      else if (v != null && v0 != null && bank.periods.length > 1 && v0 !== 0) {
        var change = k.fmt === pct ? (v - v0) * 10000 : (v / v0 - 1) * 100;
        var unit = k.fmt === pct ? " bp" : "%";
        note = '<span class="' + (change >= 0 ? "delta-up" : "delta-down") + '">' + (change >= 0 ? "+" : "") +
          change.toFixed(0) + unit + "</span> since " + day(first.date);
      }
      return '<div class="kpi' + (k.primary ? " kpi--primary" : "") + '"><span class="label">' + esc(k.label) + "</span>" +
        '<span class="data-lg">' + esc(k.fmt(v)) + "</span>" +
        '<p class="caption">' + (note || "&nbsp;") + "</p></div>";
    }).join("") + "</div>";

    html += cet1Scale(bank, p);

    html += '<div class="two-col"><div><h3 class="heading-md block-title">Over time</h3><div class="table-wrap"><table>' +
      "<thead><tr><th>Item</th>" + bank.periods.map(function (x) { return "<th>" + esc(day(x.date)) + "</th>"; }).join("") + "</tr></thead><tbody>" +
      TABLE_ROWS.map(function (k) {
        return "<tr><td>" + esc(k.label) + "</td>" + bank.periods.map(function (x) {
          return '<td class="data">' + esc(k.fmt(x[k.key])) + "</td>";
        }).join("") + "</tr>";
      }).join("") + "</tbody></table></div>" +
      '<p class="caption">Source: EBA 2025 EU-wide Transparency Exercise. Ratios transitional unless marked. Profit or loss is year to date.</p></div>';

    html += '<div><h3 class="heading-md block-title">Legal entity</h3><dl class="details">' +
      row("Legal name", bank.name) +
      row("LEI", '<span class="data">' + esc(bank.lei) + "</span>", true) +
      row("Jurisdiction", bank.jurisdiction) +
      row("Registered in", bank.city ? bank.city + ", " + country(bank.country) : null) +
      row("Entity status", bank.entity_status) +
      row("LEI status", bank.status ? bank.status + (bank.next_renewal ? " (renewal due " + day(bank.next_renewal) + ")" : "") : null) +
      row("BIC", (bank.bic || []).join(", ") || null) +
      row("Ultimate parent", parent(bank), true) +
      "</dl>" +
      '<p class="caption">Source: GLEIF LEI data (CC0), golden copy of ' + esc(day(DATA.meta.gleif_publish_date)) + ".</p></div></div>";

    html += annualReport(bank);

    $("result-body").innerHTML = html;
    $("result").hidden = false;
    document.title = bank.name + " · EU bank lookup";
    if (scroll) $("result").scrollIntoView({ behavior: "smooth", block: "start" });
  }

  function row(label, value, raw) {
    if (value == null || value === "") value = "–";
    return "<dt>" + esc(label) + "</dt><dd>" + (raw ? value : esc(value)) + "</dd>";
  }
  function parent(bank) {
    if (!bank.parent_lei) return null;
    var name = esc(bank.parent_name || bank.parent_lei);
    return byLei[bank.parent_lei]
      ? '<a href="#' + esc(bank.parent_lei) + '">' + name + "</a>"
      : '<a href="' + GLEIF_RECORD + esc(bank.parent_lei) + '">' + name + "</a>";
  }

  function cet1Scale(bank, p) {
    var v = p.cet1_ratio;
    if (v == null || !cet1Stats) return "";
    var max = 0.30, at = function (x) { return Math.max(0, Math.min(100, (x / max) * 100)) + "%"; };
    var vals = cet1Stats.values, below = vals.filter(function (x) { return x < v; }).length;
    var rank = vals.length ? Math.round((below / vals.length) * 100) : null;
    return '<div class="scale"><h3 class="heading-md">CET1 ratio in context</h3>' +
      '<p class="caption">' + esc(day(p.date)) + ". Higher than " + rank + "% of the " + vals.length +
      " banks in the sample. The bar is not a soundness assessment: each bank's actual requirement includes Pillar 2 and buffers.</p>" +
      '<div class="scale__track" role="img" aria-label="CET1 ratio ' + pct(v) + ", Pillar 1 minimum 4.5%, sample median " + pct(cet1Stats.median) + '">' +
        '<div class="scale__fill" style="width:' + at(v) + '"></div>' +
        '<div class="scale__mark" style="left:' + at(0.045) + '"><span>4.5% Pillar 1 minimum</span></div>' +
        '<div class="scale__mark scale__mark--median" style="left:' + at(cet1Stats.median) + '"><span>median ' + pct(cet1Stats.median) + "</span></div>" +
      "</div>" +
      '<div class="scale__axis"><span>0%</span><span>10%</span><span>20%</span><span>30%</span></div></div>';
  }
})();
