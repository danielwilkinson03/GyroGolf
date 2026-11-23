// Adapts ws sockets to the transport-agnostic room logic in shared/rooms.js.
import { Rooms as SharedRooms } from '../shared/rooms.js';

export class Rooms extends SharedRooms {
  attach(ws) {
    const conn = {
      get open() { return ws.readyState === 1; },
      send: (s) => ws.send(s),
      close: () => ws.close(),
    };
    ws.on('message', (raw) => this.receive(conn, String(raw)));
    ws.on('close', () => this.onClose(conn));
  }
}
