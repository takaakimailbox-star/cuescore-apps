import "./helpers/ja-fs.mjs";
import test from "node:test";
import assert from "node:assert/strict";
import {existsSync,readFileSync} from "node:fs";
import {resolve} from "node:path";

const root=resolve(new URL("..",import.meta.url).pathname);
const read=path=>readFileSync(resolve(root,path),"utf8");
const site=read("docs/cuescore/index.html");

test("official website has the adopted structure and published App Store CTA",()=>{
  assert.match(site,/<title>Polyscias \| Billiards Score &amp; Match Tracker<\/title>/);
  for(const id of ["features","games"])assert.match(site,new RegExp(`id="${id}"`));
  for(const label of ["記録","振り返り","成績","対応ゲーム","App Storeで見る"])assert.ok(site.includes(label));
  assert.equal((site.match(/https:\/\/apps\.apple\.com\/jp\/app\/cuescore-apps\/id6802027038/g)||[]).length,2);
  assert.doesNotMatch(site,/App Store 公開予定|Coming soon|JPA 8-Ball|CueSketch/);
});

test("website links, images and official document sources resolve inside Pages root",()=>{
  const refs=[...site.matchAll(/(?:href|src)="\.\/([^"#]+)"/g)].map(match=>match[1]);
  for(const ref of refs)assert.ok(existsSync(resolve(root,"docs",ref.split("#")[0])),`missing ${ref}`);
  for(const page of ["support","privacy","terms"]){
    const html=read(`docs/${page}.html`);
    const source=html.match(/data-source="\.\/([^"]+)"/)?.[1];
    assert.ok(source&&existsSync(resolve(root,"docs",source)),`${page} official source missing`);
    assert.match(html,/href="\.\/cuescore\/"/);
  }
});

test("all seven implemented games use official icons",()=>{
  for(const game of ["rotation","8ball","9ball","10ball","jpa-9ball","14-1","3cushion"]){
    assert.match(site,new RegExp(`site-assets/icons/game-${game}\\.svg`));
  }
});

test("GitHub Pages website does not replace the app runtime",()=>{
  const app=read("index.html"),project=read("ios/App/App.xcodeproj/project.pbxproj");
  assert.match(app,/<title>Polyscias<\/title>/);
  assert.match(project,/CURRENT_PROJECT_VERSION = 101;/);
  assert.doesNotMatch(app,/Billiards Score &amp; Match Tracker/);
});
