import { LightningElement } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import getOverview from "@salesforce/apex/LimitsController.getOverview";
import getAlertSettings from "@salesforce/apex/LimitsController.getAlertSettings";
import saveAlertSettings from "@salesforce/apex/LimitsController.saveAlertSettings";
import findPeople from "@salesforce/apex/LimitsController.findPeople";
import sendTestAlert from "@salesforce/apex/LimitsController.sendTestAlert";

const NUMBER = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });

/** A plain number with its unit, in the largest sensible size: 2048 MB -> "2 GB". */
export function formatAmount(value, unit) {
  const n = Number(value) || 0;
  if (unit === "MB") {
    return n >= 1024 ? `${NUMBER.format(n / 1024)} GB` : `${NUMBER.format(n)} MB`;
  }
  if (unit === "bytes") {
    const mb = n / 1048576;
    return mb >= 1 ? `${NUMBER.format(mb)} MB` : `${NUMBER.format(n / 1024)} KB`;
  }
  if (unit === "chars") {
    return `${NUMBER.format(n)} characters`;
  }
  if (unit === "ms") {
    return `${NUMBER.format(n)} ms`;
  }
  return NUMBER.format(n);
}

/** ok under 75 %, warn from 75 %, high from 90 %, none without a limit. */
export function tone(percent) {
  if (percent === null || percent === undefined) return "none";
  if (percent >= 90) return "high";
  if (percent >= 75) return "warn";
  return "ok";
}

/** What the page shows for one limit. */
export function view(item) {
  const hasMax = item.max !== null && item.max !== undefined;
  const p = hasMax ? item.percent ?? 0 : null;
  const t = tone(p);
  return {
    key: item.key,
    label: item.label,
    usedBy: item.usedBy,
    percent: p,
    percentText: hasMax ? `${p}%` : "",
    usedText: formatAmount(item.used, item.unit),
    maxText: hasMax ? formatAmount(item.max, item.unit) : "",
    leftText: hasMax
      ? `${formatAmount(Math.max(item.max - item.used, 0), item.unit)} left`
      : "",
    hasMax,
    cardClass: `limit limit_${t}`,
    badgeClass: `badge badge_${t}`,
    barStyle: `width: ${Math.min(Math.max(p ?? 0, 0), 100)}%`
  };
}

export default class LimitsBoard extends LightningElement {
  overview;
  alerts;
  loading = true;
  error;
  search = "";
  showAllMore = false;
  showUnusedLicenses = false;

  // alert form (managers)
  formEnabled = false;
  formLevel = "90";
  formPeople = [];
  peopleTerm = "";
  peopleFound = [];
  saving = false;
  testing = false;

  connectedCallback() {
    this.load();
  }

  async load() {
    this.loading = true;
    this.error = undefined;
    try {
      const [overview, alerts] = await Promise.all([
        getOverview(),
        getAlertSettings()
      ]);
      this.overview = overview;
      this.setAlerts(alerts);
    } catch (e) {
      this.error = messageOf(e);
    } finally {
      this.loading = false;
    }
  }

  setAlerts(alerts) {
    this.alerts = alerts;
    this.formEnabled = alerts.enabled;
    this.formLevel = String(alerts.level);
    this.formPeople = (alerts.recipients || []).map((p) => ({ ...p }));
  }

  handleRefresh() {
    this.load();
  }

  // ---------- the limits ----------

  get ready() {
    return !this.loading && !!this.overview;
  }

  get asOfText() {
    return this.overview?.asOf
      ? new Date(this.overview.asOf).toLocaleString(undefined, {
          dateStyle: "medium",
          timeStyle: "short"
        })
      : "";
  }

  get notes() {
    return this.overview?.notes || [];
  }

  get hasNotes() {
    return this.notes.length > 0;
  }

  get closest() {
    const o = this.overview;
    if (!o) return [];
    return [...o.main, ...o.more, ...o.code]
      .filter((i) => i.max > 0)
      .sort((a, b) => b.percent - a.percent)
      .slice(0, 3)
      .map(view);
  }

  get mainLimits() {
    return (this.overview?.main || []).map(view);
  }

  get codeLimits() {
    return (this.overview?.code || []).map(view);
  }

  /** Licenses with seats in use; the unused ones (0 used) only after "Show unused". */
  get licenses() {
    return this.shownLicenses(this.overview?.licenses);
  }

  get permLicenses() {
    return this.shownLicenses(this.overview?.permLicenses);
  }

  shownLicenses(list) {
    return (list || [])
      .filter((l) => this.showUnusedLicenses || l.used > 0)
      .map(view);
  }

  get hasPermLicenses() {
    return this.permLicenses.length > 0;
  }

  get unusedLicenseCount() {
    const o = this.overview;
    if (!o) return 0;
    return [...(o.licenses || []), ...(o.permLicenses || [])].filter(
      (l) => !(l.used > 0)
    ).length;
  }

  get hasLicenses() {
    const o = this.overview;
    return !!o && (o.licenses || []).length + (o.permLicenses || []).length > 0;
  }

  get licenseToggleLabel() {
    const n = this.unusedLicenseCount;
    return this.showUnusedLicenses
      ? "Hide unused licenses"
      : `Show ${n} unused ${n === 1 ? "license" : "licenses"}`;
  }

  get canToggleLicenses() {
    return this.unusedLicenseCount > 0;
  }

  get noLicenseInUse() {
    return !this.showUnusedLicenses && this.licenses.length + this.permLicenses.length === 0;
  }

  handleToggleLicenses() {
    this.showUnusedLicenses = !this.showUnusedLicenses;
  }

  get fileLinks() {
    return (this.overview?.fileLinks || []).map(view);
  }

  get hasFileLinks() {
    return this.fileLinks.length > 0;
  }

  get topLinks() {
    return (this.overview?.topLinks || []).map((l, i) => ({
      key: `${i}-${l.name}`,
      name: l.name,
      views: NUMBER.format(l.views || 0),
      lastViewed: l.lastViewed ? new Date(l.lastViewed).toLocaleDateString() : "—"
    }));
  }

  get hasTopLinks() {
    return this.topLinks.length > 0;
  }

  /** Every other org limit, fullest first, matching the search. */
  get moreLimits() {
    const q = this.search.trim().toLowerCase();
    return (this.overview?.more || [])
      .filter(
        (i) =>
          !q ||
          i.label.toLowerCase().includes(q) ||
          i.key.toLowerCase().includes(q)
      )
      .sort((a, b) => b.percent - a.percent || a.label.localeCompare(b.label))
      .map(view);
  }

  get shownMore() {
    return this.showAllMore || this.search ? this.moreLimits : this.moreLimits.slice(0, 12);
  }

  get canShowAllMore() {
    return !this.showAllMore && !this.search && this.moreLimits.length > 12;
  }

  get moreCount() {
    return (this.overview?.more || []).length;
  }

  get noMoreMatch() {
    return this.search && this.moreLimits.length === 0;
  }

  handleSearch(event) {
    this.search = event.target.value || "";
  }

  handleShowAll() {
    this.showAllMore = true;
  }

  // ---------- alerts ----------

  get canManage() {
    return this.alerts?.canManage === true;
  }

  get alertSummary() {
    const a = this.alerts;
    if (!a) return "";
    if (!a.enabled) return "Alerts are off.";
    const n = a.recipients.length;
    return `Alerts are on: every hour, limits at ${a.level}% or more are emailed to ${n} ${
      n === 1 ? "person" : "people"
    }.`;
  }

  get lastSentText() {
    return this.alerts?.lastSentOn
      ? `Last alert email: ${new Date(this.alerts.lastSentOn + "T00:00:00").toLocaleDateString()}.`
      : "";
  }

  get jobMissing() {
    return this.alerts?.enabled && !this.alerts?.scheduled;
  }

  get levelOptions() {
    return ["75", "80", "85", "90", "95"].map((v) => ({ label: `${v}%`, value: v }));
  }

  get peopleFull() {
    return this.formPeople.length >= (this.alerts?.maxRecipients || 10);
  }

  get pills() {
    return this.formPeople.map((p) => ({
      type: "avatar",
      label: p.name,
      name: p.id,
      fallbackIconName: "standard:user",
      variant: "circle",
      title: p.email
    }));
  }

  get foundShown() {
    const picked = new Set(this.formPeople.map((p) => p.id));
    return this.peopleFound
      .filter((p) => !picked.has(p.id))
      .map((p) => ({ ...p, title: `${p.name} (${p.email})` }));
  }

  get hasFound() {
    return this.foundShown.length > 0;
  }

  get saveDisabled() {
    return this.saving;
  }

  get testDisabled() {
    return this.testing || !(this.alerts?.recipients || []).length;
  }

  handleEnabled(event) {
    this.formEnabled = event.target.checked;
  }

  handleLevel(event) {
    this.formLevel = event.detail.value;
  }

  handlePeopleTerm(event) {
    this.peopleTerm = event.target.value || "";
    if (this.peopleTerm.trim().length < 2) {
      this.peopleFound = [];
      return;
    }
    // an answer for older letters is dropped in lookUp()
    this.lookUp(this.peopleTerm);
  }

  async lookUp(term) {
    try {
      const found = await findPeople({ term });
      if (term === this.peopleTerm) {
        this.peopleFound = found;
      }
    } catch (e) {
      this.toast("Could not search people", messageOf(e), "error");
    }
  }

  handlePick(event) {
    const id = event.currentTarget.dataset.id;
    const p = this.peopleFound.find((x) => x.id === id);
    if (p && !this.peopleFull && !this.formPeople.some((x) => x.id === id)) {
      this.formPeople = [...this.formPeople, p];
    }
    this.peopleTerm = "";
    this.peopleFound = [];
  }

  handleRemovePerson(event) {
    const id = event.detail.item.name;
    this.formPeople = this.formPeople.filter((p) => p.id !== id);
  }

  async handleSave() {
    this.saving = true;
    try {
      const saved = await saveAlertSettings({
        enabled: this.formEnabled,
        level: Number(this.formLevel),
        recipientIds: this.formPeople.map((p) => p.id)
      });
      this.setAlerts(saved);
      this.toast(
        "Alerts saved",
        saved.enabled ? "The hourly check is on." : "Alerts are off.",
        "success"
      );
    } catch (e) {
      this.toast("Alerts not saved", messageOf(e), "error");
    } finally {
      this.saving = false;
    }
  }

  async handleTest() {
    this.testing = true;
    try {
      const n = await sendTestAlert();
      this.toast(
        "Test email sent",
        `Sent to ${n} ${n === 1 ? "person" : "people"}.`,
        "success"
      );
    } catch (e) {
      this.toast("Test email not sent", messageOf(e), "error");
    } finally {
      this.testing = false;
    }
  }

  toast(title, message, variant) {
    this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
  }
}

/** The text of an Apex or JavaScript error. */
export function messageOf(e) {
  return (
    e?.body?.message ||
    (Array.isArray(e?.body) && e.body[0]?.message) ||
    e?.message ||
    "Something went wrong."
  );
}
