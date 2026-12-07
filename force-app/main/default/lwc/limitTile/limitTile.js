import { LightningElement, api } from "lwc";

/** One limit: name, what uses it, used of max, a bar and what's left (from limitsBoard's view()). */
export default class LimitTile extends LightningElement {
  @api item;
  /** compact = one line (for the long list of other limits). */
  @api compact = false;

  get tileClass() {
    return `${this.item?.cardClass || "limit"}${this.compact ? " limit_compact" : ""}`;
  }
}
