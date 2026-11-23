// Tiny auto-reconnecting WebSocket client shared by the display and the controller.

export class Net extends EventTarget {
  constructor(onOpen) {
    super();
    this.onOpen = onOpen;
    this.queue = [];
    this.connect();
  }

  connect() {
    const proto = location.protocol === 'https:' ? 'wss' : 'ws';
    this.ws = new WebSocket(`${proto}://${location.host}/ws`);
    this.ws.onopen = () => {
      this.dispatchEvent(new CustomEvent('status', { detail: 'open' }));
      this.onOpen?.(this);
      for (const m of this.queue.splice(0)) this.send(m);
    };
    this.ws.onmessage = (e) => {
      let msg;
      try { msg = JSON.parse(e.data); } catch { return; }
      this.dispatchEvent(new CustomEvent('message', { detail: msg }));
      this.dispatchEvent(new CustomEvent(msg.t, { detail: msg }));
    };
    this.ws.onclose = () => {
      this.dispatchEvent(new CustomEvent('status', { detail: 'closed' }));
      setTimeout(() => this.connect(), 1000);
    };
  }

  get connected() { return this.ws.readyState === 1; }

  send(msg) {
    if (this.ws.readyState === 1) this.ws.send(JSON.stringify(msg));
    else this.queue.push(msg);
  }

  on(type, fn) {
    this.addEventListener(type, (e) => fn(e.detail));
  }
}
