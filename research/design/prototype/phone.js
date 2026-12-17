// Preview contract. The game adapter must supply confirmed lifecycle events.
class PhoneSession {
  constructor() {
    this.epoch = 0;
    this.online = true;
    this.open();
  }
  open() {
    if (this.visible) return;
    this.visible = true;
    this.native = null;
    this.interruptions = [];
    this.epoch++;
  }
  close() {
    this.visible = false;
    this.interruptions = [];
    this.native = null;
    this.epoch++;
  }
  get owner() {
    if (!this.visible) return 'Closed';
    return this.interruptions.at(-1)?.name || this.native?.name ||
      (this.online ? 'Neon' : 'Original phone');
  }
  launch(name) {
    if (this.owner !== 'Neon') return;
    this.native = {name, token:++this.epoch};
    return this.native.token;
  }
  interrupt(name) {
    if (!this.visible || this.interruptions.some(event=>event.name===name)) return;
    const token = ++this.epoch;
    this.interruptions.push({name, token});
    return token;
  }
  finish(token) {
    if (!token || !this.visible) return false;
    if (this.native?.token === token) {
      this.native = null;
      return true;
    }
    const index = this.interruptions.findIndex(event=>event.token===token);
    if (index < 0) return false;
    this.interruptions.splice(index,1);
    return true;
  }
}
