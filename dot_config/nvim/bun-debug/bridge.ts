// Speaks the Debug Adapter Protocol on stdin and stdout, and passes it to Bun's
// own debug adapter (the one its VS Code extension uses). Neovim runs the built
// adapter.js; run build.sh after changing this file.
import { rmSync } from "node:fs";
import { WebSocketDebugAdapter } from "./bun/packages/bun-debug-adapter-protocol/src/debugger/adapter.ts";

const adapter = new WebSocketDebugAdapter();
let seq = 1;
const requests = new Map<number, any>(); // setBreakpoints waiting for a response
function send(message: object) {
  const body = Buffer.from(JSON.stringify({ ...message, seq: seq++ }));
  process.stdout.write(`Content-Length: ${body.length}\r\n\r\n`);
  process.stdout.write(body);
}

adapter.on("Adapter.response", send);
adapter.on("Adapter.event", (event: any) => {
  // The output panel shows plain text: no colors, no "clear screen" from --watch.
  if (event.event === "output") {
    const output = event.body.output.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "");
    if (!output) return;
    event = { ...event, body: { ...event.body, output } };
  }
  send(event);
});
adapter.on("Adapter.error", (error: Error) => console.error(error));

// `bun --watch` restarts the program in place, which drops the connection and
// connects again. Bun can't listen on a socket file that still exists, so remove
// it once connected; and a new connection has to be set up like the first one.
let setup: any;
let connections = 0;
let attached = false; // to a program that was already running
adapter.on("Inspector.connected", () => {
  const url = new URL(adapter.url);
  if (url.protocol === "ws+unix:") rmSync(url.pathname, { force: true });
  if (++connections > 1) adapter.initialize(setup);
});
// After a restart, or when attaching, a file can be loaded before its breakpoints
// arrive, and the adapter then never activates them. Set them again once the file is known.
const wanted = new Map<string, any>(); // path -> the client's last setBreakpoints
const ids = new Map<string, (number | undefined)[]>(); // path -> ids the client knows
adapter.on("Adapter.response", (response: any) => {
  const request = requests.get(response.request_seq);
  requests.delete(response.request_seq);
  if (request && response.success) {
    ids.set(request.source.path, response.body.breakpoints.map((b: any) => b.id));
  }
});
adapter.on("Debugger.scriptParsed", ({ url }: { url: string }) => {
  if ((connections < 2 && !attached) || !wanted.get(url)?.breakpoints?.length) return;
  setTimeout(async () => {
    const { breakpoints } = await adapter.setBreakpoints(wanted.get(url));
    breakpoints.forEach((breakpoint: any, i: number) => {
      const id = ids.get(url)?.[i] ?? breakpoint.id;
      send({ type: "event", event: "breakpoint", body: { reason: "changed", breakpoint: { ...breakpoint, id } } });
    });
  }, 50);
});
adapter.on("Inspector.disconnected", () => {
  send({ type: "event", event: "continued", body: { threadId: 1, allThreadsContinued: true } });
});

let buffer = Buffer.alloc(0);
process.stdin.on("data", (chunk: Buffer) => {
  buffer = Buffer.concat([buffer, chunk]);
  for (;;) {
    const end = buffer.indexOf("\r\n\r\n");
    if (end < 0) return;
    const length = Number(/Content-Length: (\d+)/i.exec(buffer.toString("latin1", 0, end))?.[1]);
    if (buffer.length < end + 4 + length) return;
    const message = JSON.parse(buffer.toString("utf8", end + 4, end + 4 + length));
    buffer = buffer.subarray(end + 4 + length);
    if (message.command === "initialize") setup = message.arguments;
    if (message.command === "attach") attached = true;
    if (message.command === "setBreakpoints") {
      requests.set(message.seq, message.arguments);
      // now, not when answered: the file can be reported as loaded in between
      wanted.set(message.arguments.source.path, message.arguments);
    }
    adapter.emit("Adapter.request", message);
  }
});
process.stdin.on("end", () => {
  adapter.close();
  process.exit(0);
});
