// Feeds holiday and geofence messages into flows.json and checks what reaches NATS; run by `task k8s:validate-node-red`.
const assert = require("node:assert");
const path = require("node:path");
const helper = require("node-red-node-test-helper");

// Node-RED itself comes from the image the app deploys, not from package.json.
const NODE_RED_DIRS = [process.cwd(), "/usr/src/node-red"];
const redPath = require.resolve("node-red", { paths: NODE_RED_DIRS });
const coreNode = (file) =>
  require(require.resolve(`@node-red/nodes/core/${file}`, { paths: [path.dirname(redPath), ...NODE_RED_DIRS] }));
helper.init(redPath);

const FLOWS = require("./flows.json");
const byName = (name) => {
  const hits = FLOWS.filter((n) => n.name === name);
  assert.strictEqual(hits.length, 1, `exactly one node named ${name}`);
  return hits[0];
};
const byType = (type) => FLOWS.filter((n) => n.type === type);

// Nodes that reach outside become stand-ins with the same id: mail and holiday pass the test's message on, NATS records.
const PASS_ON = ["e-mail in", "feiertageDE"];
const RECORD = ["nats-suite-publish", "debug"];
function testFlow() {
  return FLOWS.filter((n) => n.type !== "nats-suite-server").map((n) => {
    if (PASS_ON.includes(n.type)) {
      return { id: n.id, z: n.z, type: "function", name: n.name, func: "return msg;", outputs: 1, wires: n.wires };
    }
    if (RECORD.includes(n.type)) {
      return { id: n.id, z: n.z, type: "helper", name: n.name };
    }
    return n;
  });
}

const NODES = [
  coreNode("function/10-function.js"),
  coreNode("function/10-switch.js"),
  coreNode("function/15-change.js"),
  require("node-red-contrib-moment/moment/nrmoment.js"),
];

// Sends msg into the node and returns what the recording nodes got within a short wait.
async function run(intoName, msg, recordNames) {
  const got = Object.fromEntries(recordNames.map((r) => [r, []]));
  for (const r of recordNames) {
    helper.getNode(byName(r).id).on("input", (m) => got[r].push(m));
  }
  helper.getNode(byName(intoName).id).receive(msg);
  await new Promise((resolve) => setTimeout(resolve, 300));
  return got;
}

const warnings = () =>
  helper
    .log()
    .args.map((a) => a[0])
    .filter((e) => e.level === helper.log().WARN && e.type === "function")
    .map((e) => e.msg);

describe("flows.json", function () {
  beforeEach(function (done) {
    helper.startServer(done);
  });
  afterEach(function (done) {
    helper.unload().then(() => helper.stopServer(done));
  });
  const load = () => new Promise((resolve) => helper.load(NODES, testFlow(), resolve));

  describe("Ausschlafen Feiertage", function () {
    const LOCKS = {
      "knx.command.5.3.20": "Beschattung.OG.Abstellraum.Raffstore.Sperren",
      "knx.command.5.3.80": "Beschattung.OG.Schlafzimmer-Gregory.Vorhang.Sperren",
      "knx.command.5.3.120": "Beschattung.OG.Schlafzimmer-Luis.Vorhang.Sperren",
      "knx.command.5.3.160": "Beschattung.OG.Schlafzimmer-Eltern.Vorhang.Sperren",
    };

    it("sends one lock command per room on a holiday that falls on a weekday", async function () {
      await load();
      // 2027-07-21 is a Wednesday.
      const got = await run("Feiertage", { payload: true, date: "2027-07-21" }, ["knx.command"]);
      const sent = got["knx.command"].map((m) => [m.topic, m.payload]);
      assert.deepStrictEqual(
        sent.sort(),
        Object.keys(LOCKS)
          .map((topic) => [topic, { value: true, dpt: "1.003" }])
          .sort(),
      );
    });

    for (const [day, date] of [
      ["Saturday", "2027-07-24"],
      ["Sunday", "2027-07-25"],
    ]) {
      it(`sends nothing on a holiday that falls on a ${day}`, async function () {
        await load();
        const got = await run("Feiertage", { payload: true, date }, ["knx.command"]);
        assert.deepStrictEqual(got["knx.command"], []);
      });
    }

    it("sends nothing on a weekday that is no holiday", async function () {
      await load();
      const got = await run("Feiertage", { payload: false, date: "2027-07-21" }, ["knx.command"]);
      assert.deepStrictEqual(got["knx.command"], []);
    });

    // The switch behind the request node; its only output feeds "Warnung".
    const replySwitch = () =>
      byType("switch").find((n) => n.wires.flat().includes(byName("Warnung").id)).id;
    const reply = async (msg) => {
      await load();
      helper.getNode(replySwitch()).receive(msg);
      await new Promise((resolve) => setTimeout(resolve, 300));
      return warnings();
    };

    it("stays quiet when the bridge accepts a command", async function () {
      assert.deepStrictEqual(await reply({ topic: "knx.command.5.3.20", payload: { outcome: "accepted" } }), []);
    });

    it("warns when the bridge rejects a command", async function () {
      const warned = await reply({
        topic: "knx.command.5.3.80",
        payload: { outcome: "rejected", reason: "not_writable" },
      });
      assert.deepStrictEqual(warned, ["knx.command.5.3.80 not accepted (rejected: not_writable)"]);
    });

    it("warns when a request fails", async function () {
      // On a timeout the palette sends the request on, with msg.error.
      const warned = await reply({
        topic: "knx.command.5.3.120",
        payload: { value: true, dpt: "1.003" },
        error: { code: "TIMEOUT", message: "Request timeout after 5000ms" },
      });
      assert.deepStrictEqual(warned, ["knx.command.5.3.120 not accepted (TIMEOUT: Request timeout after 5000ms)"]);
    });
  });

  describe("Geofence", function () {
    const PEOPLE = [
      ["Alexander", "Person.Alexander.Präsenz", "Person.Vanessa.Präsenz"],
      ["Vanessa", "Person.Vanessa.Präsenz", "Person.Alexander.Präsenz"],
    ];
    // The mail node puts the text body in msg.payload and the subject in msg.topic.
    const mail = (text) => ({ topic: "UniFi Alert", payload: `${text}\n` });

    for (const [person, own, other] of PEOPLE) {
      for (const [event, present] of [
        ["entered UDM-Pro's geofence", true],
        ["has left UDM-Pro's geofence.", false],
      ]) {
        it(`publishes ${present} for ${person} on "${event}"`, async function () {
          await load();
          const got = await run("Apple iCloud", mail(`${person} Zimmermann ${event}`), [own, other]);
          assert.deepStrictEqual(
            got[own].map((m) => m.payload),
            [present],
          );
          assert.deepStrictEqual(got[other], []);
        });
      }
    }

    it("publishes nothing for any other mail", async function () {
      await load();
      const got = await run("Apple iCloud", mail("A new device connected to the network."), [
        "Person.Alexander.Präsenz",
        "Person.Vanessa.Präsenz",
      ]);
      assert.deepStrictEqual(got["Person.Alexander.Präsenz"], []);
      assert.deepStrictEqual(got["Person.Vanessa.Präsenz"], []);
    });
  });
});
