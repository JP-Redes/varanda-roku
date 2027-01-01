// Roda cada tests/test_*.brs no interpretador brs-node, em paralelo, com a conta simulada por tests/base.brs.
const { execFile } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const root = path.resolve(__dirname, "..");
const cli = path.join(root, "node_modules", "brs-node", "bin", "brs.cli.js");
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "varanda-"));
const app = (name) => path.join(root, "app", name);

// As funções que usam a rede dão lugar às de base.brs.
let cloud = fs.readFileSync(app("components/tasks/cloud.brs"), "utf8");
for (const name of ["cloudServer", "cloudRequest"]) {
    const smaller = cloud.replace(new RegExp(`^function ${name}\\([\\s\\S]*?^end function`, "m"), "");
    if (smaller === cloud) throw new Error(`não encontrei ${name} em cloud.brs`);
    cloud = smaller;
}
const cloudFile = path.join(temp, "cloud.brs");
fs.writeFileSync(cloudFile, cloud);

// De http.brs, só o que não usa a rede: os testes trazem as próprias respostas.
const httpFile = path.join(temp, "http.brs");
const web = fs.readFileSync(app("source/http.brs"), "utf8");
fs.writeFileSync(httpFile, ["announcedSize", "freshPath"].map((name) => web.match(new RegExp(`^function ${name}\\([\\s\\S]*?^end function`, "m"))[0]).join("\n\n"));

// PairTask e PartyTask têm um init cada; aqui interessam só as contas.
const pairFile = path.join(temp, "PairTask.brs");
fs.writeFileSync(pairFile, fs.readFileSync(app("components/tasks/PairTask.brs"), "utf8").replace(/^sub init\(\)[\s\S]*?^end sub/m, ""));

// Os testes falam português em qualquer computador.
const util = fs.readFileSync(app("source/util.brs"), "utf8");
const utilFile = path.join(temp, "util.brs");
fs.writeFileSync(utilFile, util.replace(/^function appLanguage\([\s\S]*?^end function/m, 'function appLanguage() as string\n    return "pt"\nend function'));

const shared = [utilFile, httpFile, app("source/look.brs"), app("source/addons.brs"), app("source/store.brs"), app("source/prefs.brs"), app("source/prefpages.brs"), app("components/tasks/captions.brs"), app("components/tasks/advice.brs"), app("source/services.brs"), app("source/live.brs"), app("components/tasks/debrid.brs"), app("components/tasks/saved.brs"), app("components/tasks/jellyfin.brs"), app("components/tasks/plex.brs"), app("components/tasks/outside.brs"), app("components/tasks/trailer.brs"), app("components/tasks/iptv.brs"), app("components/tasks/tvaddons.brs"), app("components/tasks/blur.brs"), app("components/tasks/epg.brs"), app("components/tasks/collections.brs"), app("components/tasks/history.brs"), app("components/tasks/more.brs"), app("components/tasks/comments.brs"), app("components/tasks/ratings.brs"), app("components/tasks/update.brs"), app("source/party.brs"), app("components/tasks/room.brs"), app("components/tasks/PartyTask.brs"), cloudFile, pairFile, path.join(__dirname, "base.brs")];

// Escala de letras descrita em look.brs.
const scale = new Set([27, 30, 36, 54, 75, 96]);
const strays = [];
for (const name of fs.readdirSync(app("components"), { recursive: true })) {
    if (!/\.(xml|brs)$/.test(name)) continue;
    const text = fs.readFileSync(path.join(app("components"), name), "utf8");
    for (const [found, a, b] of text.matchAll(/\.ttf" size="(\d+)"|(?:face|sharedFont)\("\w+", (\d+)/g)) {
        if (!scale.has(Number(a || b))) strays.push(`${name}: ${found}`);
    }
}
console.log(strays.length ? `FALHOU  tamanho de letra fora da escala\n${strays.join("\n")}` : "passou  escala de letras");

// Abertura: o símbolo e o nome, juntos, param no meio da tela. O símbolo vai 149 px para cada lado do ponto dele;
// em nome.png, as letras vão de 2 a 962.
const intro = fs.readFileSync(app("components/MainScene.xml"), "utf8");
const resting = (id) => [...intro.matchAll(new RegExp(`keyValue="\\[(\\[.*?\\])\\]" fieldToInterp="${id}\\.translation"`, "g"))].map(([, list]) => Number(list.match(/\[([\d.]+),[\d.]+\]$/)[1]));
const marks = resting("introMark");
const names = resting("introName");
const centered = marks.length === 2 && names.length === 2 && marks.every((x, i) => Math.abs((x - 149 + names[i] + 962) / 2 - 960) <= 2);
console.log(centered ? "passou  abertura no meio da tela" : `FALHOU  abertura fora do meio da tela: símbolo ${marks}, nome ${names}`);

// O findNode de um componente começa por ele mesmo: quem o usa não pode dar a ele o id de uma peça de dentro.
const inner = {};
const uses = [];
for (const name of fs.readdirSync(app("components"), { recursive: true })) {
    if (!name.endsWith(".xml")) continue;
    const text = fs.readFileSync(path.join(app("components"), name), "utf8");
    inner[text.match(/<component name="(\w+)"/)[1]] = new Set([...text.matchAll(/<(?!field)\w+ id="(\w+)"/g)].map(([, id]) => id));
    for (const [, kind, id] of text.matchAll(/<(\w+) id="(\w+)"/g)) uses.push([name, kind, id]);
}
const clashes = uses.filter(([, kind, id]) => inner[kind] && inner[kind].has(id));
console.log(clashes.length ? `FALHOU  id igual ao de uma peça de dentro\n${clashes.join("\n")}` : "passou  ids dos componentes");

// Todo texto da tela tem as duas traduções, com os mesmos espaços nas pontas.
const spoken = new Set();
for (const name of fs.readdirSync(path.join(root, "app"), { recursive: true })) {
    if (!/\.(xml|brs|html)$/.test(name)) continue;
    const text = fs.readFileSync(app(name), "utf8");
    if (name.endsWith(".brs")) {
        for (const [, words] of text.matchAll(/\btxt\("((?:[^"]|"")*)"\)/g)) spoken.add(words);
        for (const [table] of text.matchAll(/^function (?:genreTable|groupLabel|languageName|typeLabel)\([\s\S]*?^end function/gm)) {
            for (const [, words] of table.matchAll(/: "([^"]+)"/g)) spoken.add(words);
        }
    } else if (name.endsWith(".xml")) {
        for (const [, words] of text.matchAll(/\btext="([^"]+)"/g)) spoken.add(words.replaceAll("&#10;", "\n"));
    } else {
        for (const [, words] of text.matchAll(/\[\[(.+?)\]\]/g)) spoken.add(words);
    }
}
const ends = (text) => [text.match(/^\s*/)[0], text.match(/\s*$/)[0]].join("|");
const untold = [];
const languages = fs.readdirSync(app("lang")).map((name) => name.replace(".json", ""));
const offered = [...fs.readFileSync(utilFile, "utf8").match(/^function appLanguages\([\s\S]*?^end function/m)[0].matchAll(/\["(\w\w)", /g)].map(([, code]) => code);
if (offered.filter((code) => code !== "pt").sort().join() !== languages.sort().join()) untold.push(`idiomas da tela: ${offered}; arquivos: ${languages}`);
for (const language of languages) {
    const known = JSON.parse(fs.readFileSync(app(`lang/${language}.json`), "utf8"));
    for (const words of spoken) {
        if (known[words] === undefined) untold.push(`${language}: falta "${words}"`);
        else if (known[words] !== "" && ends(known[words]) !== ends(words)) untold.push(`${language}: espaços diferentes em "${words}"`);
    }
    for (const words of Object.keys(known)) if (!spoken.has(words)) untold.push(`${language}: sobra "${words}"`);
}
console.log(untold.length ? `FALHOU  traduções\n${untold.join("\n")}` : `passou  traduções  ${spoken.size} textos`);

const tests = fs.readdirSync(__dirname).filter((name) => /^test_.*\.brs$/.test(name));

const run = (name) => new Promise((resolve) => {
    execFile(process.execPath, [cli, "--no-sg", ...shared, path.join(__dirname, name)], { cwd: temp, timeout: 45000 }, (error, stdout, stderr) => {
        const passed = (stdout.match(/^ok /gm) || []).length;
        // "fim" prova que o arquivo chegou à última linha, sem erro de execução no meio.
        const good = !error && /^fim$/m.test(stdout) && !/^FALHOU /m.test(stdout) && passed > 0;
        console.log(`${good ? "passou" : "FALHOU"}  ${name}  ${passed} verificações`);
        if (!good) console.log(stdout + stderr);
        resolve(good);
    });
});

// As telas de tests/telas, com os componentes de verdade.
const runScreens = () => new Promise((resolve) => {
    const pkg = path.join(temp, "pkg");
    fs.cpSync(path.join(root, "app"), pkg, { recursive: true });
    for (const name of ["TestScene.xml", "TestScene.brs"]) fs.copyFileSync(path.join(__dirname, "telas", name), path.join(pkg, "components", name));
    fs.copyFileSync(path.join(__dirname, "telas", "main.brs"), path.join(pkg, "source", "main.brs"));
    const sources = fs.readdirSync(path.join(pkg, "source")).map((name) => `source/${name}`);
    execFile(process.execPath, [cli, "--root", ".", ...sources], { cwd: pkg, timeout: 60000 }, (error, stdout, stderr) => {
        const passed = (stdout.match(/^ok /gm) || []).length;
        const good = !error && /^fim$/m.test(stdout) && !/^FALHOU /m.test(stdout) && passed > 0;
        console.log(`${good ? "passou" : "FALHOU"}  telas  ${passed} verificações`);
        if (!good) console.log(stdout + stderr);
        resolve(good);
    });
});

Promise.all([...tests.map(run), runScreens()]).then((results) => {
    fs.rmSync(temp, { recursive: true, force: true });
    process.exitCode = strays.length === 0 && centered && clashes.length === 0 && untold.length === 0 && results.length > 0 && results.every(Boolean) ? 0 : 1;
});
