// Hostinger (Node.js web app) entry point — same approach as Brighttemp.
// Set the startup file to server.js and run `npm run build` before starting.
const { createServer } = require("http");
const next = require("next");

const port = parseInt(process.env.PORT || "3000", 10);
const hostname = process.env.HOSTNAME || "localhost";
// Tell Next its real port: after a server-action redirect it fetches the
// target page internally, and without this it assumes :3000.
const app = next({ dev: false, hostname, port });
const handle = app.getRequestHandler();

app.prepare().then(() => {
  createServer((req, res) => handle(req, res)).listen(port, () => {
    console.log(`> Ready on port ${port}`);
  });
});
