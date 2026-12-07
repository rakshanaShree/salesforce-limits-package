import { createElement } from "lwc";
import LimitsBoard, { formatAmount, tone, view, messageOf } from "c/limitsBoard";
import getOverview from "@salesforce/apex/LimitsController.getOverview";
import getAlertSettings from "@salesforce/apex/LimitsController.getAlertSettings";
import saveAlertSettings from "@salesforce/apex/LimitsController.saveAlertSettings";
import findPeople from "@salesforce/apex/LimitsController.findPeople";
import sendTestAlert from "@salesforce/apex/LimitsController.sendTestAlert";

jest.mock("@salesforce/apex/LimitsController.getOverview", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/LimitsController.getAlertSettings", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/LimitsController.saveAlertSettings", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/LimitsController.findPeople", () => ({ default: jest.fn() }), { virtual: true });
jest.mock("@salesforce/apex/LimitsController.sendTestAlert", () => ({ default: jest.fn() }), { virtual: true });

const item = (key, label, used, max, unit = "") => ({
  key,
  label,
  used,
  max,
  unit,
  percent: max ? Math.floor((used * 100) / max) : null
});

const OVERVIEW = {
  orgName: "Acme",
  asOf: "2026-12-08T05:00:00.000Z",
  main: [
    item("DataStorageMB", "Data storage", 9400, 10240, "MB"),
    item("DailyApiRequests", "API requests (24 h)", 50000, 100000)
  ],
  more: [
    item("DailyStreamingApiEvents", "Daily Streaming Api Events", 10, 1000),
    item("HourlyODataCallout", "Hourly O Data Callout", 9000, 10000)
  ],
  code: [item("ApexCode", "Apex code size", 1200000, 6000000, "chars")],
  licenses: [item("UL:Salesforce", "Salesforce", 10, 10), item("UL:Chatter Free", "Chatter Free", 0, 5000)],
  permLicenses: [item("PSL:Scheduler", "Scheduler", 0, 10)],
  fileLinks: [item("FileLinks", "Public file links", 4, null)],
  topLinks: [{ name: "Price list.pdf", views: 12, lastViewed: "2026-12-01T00:00:00.000Z" }],
  notes: []
};

const MANAGER = {
  canManage: true,
  enabled: true,
  level: 90,
  recipients: [{ id: "005A", name: "Ann Admin", email: "ann@acme.example" }],
  scheduled: true,
  lastSentOn: null,
  maxRecipients: 10
};

const flush = () => new Promise((r) => setTimeout(r, 0));

async function board(alerts = MANAGER, overview = OVERVIEW) {
  getOverview.mockResolvedValue(overview);
  getAlertSettings.mockResolvedValue(alerts);
  const el = createElement("c-limits-board", { is: LimitsBoard });
  document.body.appendChild(el);
  await flush();
  await flush();
  return el;
}

describe("c-limits-board", () => {
  afterEach(() => {
    while (document.body.firstChild) document.body.removeChild(document.body.firstChild);
    jest.clearAllMocks();
  });

  it("shows the limits, fullest first where it matters", async () => {
    const el = await board();
    const root = el.shadowRoot;
    expect(root.querySelector(".sub").textContent).toContain("Acme");
    const sections = [...root.querySelectorAll(".section-title")].map((h) => h.textContent);
    expect(sections).toEqual([
      "Closest to the limit",
      "Storage and daily limits",
      "Licenses",
      "Code and jobs",
      "Public file links",
      "All other org limits (2)"
    ]);
    const closest = [...root.querySelectorAll(".grid_3 c-limit-tile")].map((t) => t.item.key);
    expect(closest).toEqual(["DataStorageMB", "HourlyODataCallout", "DailyApiRequests"]);
    const more = [...root.querySelectorAll(".grid_compact c-limit-tile")].map((t) => t.item.key);
    expect(more).toEqual(["HourlyODataCallout", "DailyStreamingApiEvents"]);
    expect(root.querySelector("table.links").textContent).toContain("Price list.pdf");
    expect(root.querySelector(".notes")).toBeNull();
  });

  it("shows licenses in use, and the unused ones on request", async () => {
    const el = await board();
    const root = el.shadowRoot;
    const keys = () => [...root.querySelectorAll("c-limit-tile")].map((t) => t.item.key).filter((k) => /^(UL|PSL):/.test(k));
    expect(keys()).toEqual(["UL:Salesforce"]);
    expect(root.querySelector(".sub-title")).toBeNull();
    const toggle = root.querySelector(".license-toggle");
    expect(toggle.label).toBe("Show 2 unused licenses");
    toggle.click();
    await flush();
    expect(keys()).toEqual(["UL:Salesforce", "UL:Chatter Free", "PSL:Scheduler"]);
    expect(root.querySelector(".sub-title").textContent).toBe("Permission set licenses");
    expect(root.querySelector(".license-toggle").label).toBe("Hide unused licenses");
  });

  it("says when no license is in use", async () => {
    const el = await board(MANAGER, { ...OVERVIEW, licenses: [item("UL:Chatter Free", "Chatter Free", 0, 5000)], permLicenses: [] });
    expect(el.shadowRoot.textContent).toContain("No license has seats in use.");
    expect(el.shadowRoot.querySelector(".license-toggle").label).toBe("Show 1 unused license");
  });

  it("finds a limit by name", async () => {
    const el = await board();
    const input = el.shadowRoot.querySelector(".more-search");
    input.value = "stream";
    input.dispatchEvent(new CustomEvent("change"));
    await flush();
    const more = [...el.shadowRoot.querySelectorAll(".grid_compact c-limit-tile")];
    expect(more.map((t) => t.item.key)).toEqual(["DailyStreamingApiEvents"]);
    input.value = "nothing like this";
    input.dispatchEvent(new CustomEvent("change"));
    await flush();
    expect(el.shadowRoot.querySelector(".quiet").textContent).toContain("No limit matches");
  });

  it("says which parts a user can't see", async () => {
    const el = await board(MANAGER, {
      ...OVERVIEW,
      licenses: [],
      permLicenses: [],
      code: [],
      notes: ['Licenses: you need "View Setup and Configuration" to see this.']
    });
    expect(el.shadowRoot.querySelector(".notes").textContent).toContain("View Setup");
    const sections = [...el.shadowRoot.querySelectorAll(".section-title")].map((h) => h.textContent);
    expect(sections).not.toContain("Licenses");
    expect(sections).not.toContain("Code and jobs");
  });

  it("shows the alerts to a viewer without the form", async () => {
    const el = await board({ ...MANAGER, canManage: false });
    const alerts = el.shadowRoot.querySelector(".alerts");
    expect(alerts.querySelector(".summary").textContent).toContain("limits at 90% or more are emailed to 1 person");
    expect(alerts.querySelector(".form")).toBeNull();
    expect(alerts.textContent).toContain("Salesforce Limits Manager");
  });

  it("lets a manager pick people, save and send a test", async () => {
    getOverview.mockResolvedValue(OVERVIEW);
    getAlertSettings.mockResolvedValue({ ...MANAGER, enabled: false, recipients: [] });
    const el = createElement("c-limits-board", { is: LimitsBoard });
    document.body.appendChild(el);
    await Promise.resolve();
    await Promise.resolve();
    await Promise.resolve();
    const root = el.shadowRoot;
    expect(root.querySelector(".summary").textContent).toContain("Alerts are off");

    findPeople.mockResolvedValue([{ id: "005B", name: "Bala Ops", email: "bala@acme.example" }]);
    const search = root.querySelector(".people lightning-input");
    search.value = "ba";
    search.dispatchEvent(new CustomEvent("change"));
    await Promise.resolve();
    await Promise.resolve();
    expect(findPeople).toHaveBeenCalledWith({ term: "ba" });
    root.querySelector(".found-btn").click();
    await Promise.resolve();
    expect(root.querySelector("lightning-pill-container").items.map((p) => p.name)).toEqual(["005B"]);

    const toggle = root.querySelector("lightning-input.enabled");
    toggle.checked = true;
    toggle.dispatchEvent(new CustomEvent("change"));
    root.querySelector(".level").dispatchEvent(new CustomEvent("change", { detail: { value: "80" } }));

    saveAlertSettings.mockResolvedValue({
      ...MANAGER,
      level: 80,
      recipients: [{ id: "005B", name: "Bala Ops", email: "bala@acme.example" }]
    });
    const buttons = [...root.querySelectorAll(".form-actions lightning-button")];
    buttons[0].click();
    await Promise.resolve();
    await Promise.resolve();
    expect(saveAlertSettings).toHaveBeenCalledWith({ enabled: true, level: 80, recipientIds: ["005B"] });
    await Promise.resolve();
    expect(root.querySelector(".summary").textContent).toContain("at 80% or more");

    sendTestAlert.mockResolvedValue(1);
    buttons[1].click();
    await Promise.resolve();
    expect(sendTestAlert).toHaveBeenCalled();
  });

  it("shows a problem reading the limits", async () => {
    getOverview.mockRejectedValue({ body: { message: "No access" } });
    getAlertSettings.mockResolvedValue(MANAGER);
    const el = createElement("c-limits-board", { is: LimitsBoard });
    document.body.appendChild(el);
    await flush();
    await flush();
    expect(el.shadowRoot.querySelector(".problem").textContent).toBe("No access");
  });
});

describe("limit formatting", () => {
  it("sizes, colours and what's left", () => {
    expect(formatAmount(2048, "MB")).toBe("2 GB");
    expect(formatAmount(500, "MB")).toBe("500 MB");
    expect(formatAmount(3 * 1048576, "bytes")).toBe("3 MB");
    expect(formatAmount(2048, "bytes")).toBe("2 KB");
    expect(formatAmount(1200, "chars")).toMatch(/characters$/);
    expect(formatAmount(5, "ms")).toBe("5 ms");
    expect(formatAmount(null, "")).toBe("0");
    expect([tone(null), tone(10), tone(75), tone(90)]).toEqual(["none", "ok", "warn", "high"]);
    const v = view(item("DataStorageMB", "Data storage", 9400, 10240, "MB"));
    expect(v.percentText).toBe("91%");
    expect(v.cardClass).toBe("limit limit_high");
    expect(v.barStyle).toBe("width: 91%");
    expect(v.leftText).toBe("840 MB left");
    const over = view({ ...item("X", "X", 120, 100), percent: 120 });
    expect(over.barStyle).toBe("width: 100%");
    expect(over.leftText).toBe("0 left");
    const count = view(item("FileLinks", "Links", 4, null));
    expect(count.hasMax).toBe(false);
    expect(count.cardClass).toBe("limit limit_none");
    expect(messageOf({ body: { message: "A" } })).toBe("A");
    expect(messageOf({ body: [{ message: "B" }] })).toBe("B");
    expect(messageOf(new Error("C"))).toBe("C");
    expect(messageOf(null)).toBe("Something went wrong.");
  });
});
