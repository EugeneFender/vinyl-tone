import { translations } from './languages.js?v=24';

const languageSelect = document.querySelector('#language');
const defaultTitle = document.title;
const languageKey = 'vinyl-tone-language';
const translatedFields = [
  ['data-i18n', null],
  ['data-i18n-alt', 'alt'],
  ['data-i18n-aria-label', 'aria-label'],
  ['data-i18n-content', 'content'],
].flatMap(([marker, attribute]) => [...document.querySelectorAll(`[${marker}]`)].map((element) => ({
  element,
  attribute,
  key: element.getAttribute(marker),
  fallback: attribute ? element.getAttribute(attribute) : element.textContent,
})));

let locale = 'ru';

function preferredLanguage() {
  const explicit = new URLSearchParams(window.location.search).get('lang');
  if (Object.hasOwn(translations, explicit)) return explicit;

  try {
    const saved = localStorage.getItem(languageKey);
    if (Object.hasOwn(translations, saved)) return saved;
  } catch {
    // The URL and browser preferences work without local storage.
  }

  for (const preference of navigator.languages) {
    const [language, ...subtags] = preference.toLowerCase().split('-');
    if (['ru', 'en', 'es'].includes(language)) return language;
    if (language === 'zh' && !subtags.some((tag) => ['hant', 'tw', 'hk', 'mo'].includes(tag))) {
      return 'zh-Hans';
    }
  }
  return 'ru';
}

function renderLanguage(language) {
  locale = language;
  document.querySelector('#copy-result').textContent = '';
  const strings = translations[locale];
  document.documentElement.lang = locale;
  document.title = strings.pageTitle ?? defaultTitle;
  languageSelect.value = locale;

  for (const { element, attribute, key, fallback } of translatedFields) {
    const value = strings[key] ?? fallback;
    if (attribute) {
      element.setAttribute(attribute, value);
    } else {
      element.textContent = value;
    }
  }

  for (const button of document.querySelectorAll('.deck button')) {
    button.title = button.getAttribute('aria-label');
  }
  const frame = document.querySelector('.guide-player iframe');
  if (frame) frame.title = document.querySelector('#guide-title').textContent;

  document.querySelector('.home').href = `./?lang=${locale}`;
}

languageSelect.addEventListener('change', () => {
  renderLanguage(languageSelect.value);
  const url = new URL(window.location.href);
  url.searchParams.set('lang', locale);
  history.replaceState(null, '', url);
  try {
    localStorage.setItem(languageKey, locale);
  } catch {
    // The selected language remains shareable in the URL.
  }
});

renderLanguage(preferredLanguage());
languageSelect.closest('label').hidden = false;

async function updateDownload() {
  try {
    const response = await fetch('https://api.github.com/repos/EugeneFender/vinyl-tone/releases/latest');
    if (!response.ok) return;

    const release = await response.json();
    const tag = release.tag_name;
    if (release.draft || release.prerelease || typeof tag !== 'string' || !/^v\d+\.\d+(\.\d+)?$/.test(tag)) return;

    const versionLabel = document.querySelector('[data-version]');
    if (tag.localeCompare(versionLabel.textContent, 'en', { numeric: true }) < 0) return;

    const filename = `VinylTone-${tag.slice(1)}.dmg`;
    const url = `https://github.com/EugeneFender/vinyl-tone/releases/download/${tag}/${filename}`;
    if (!release.assets?.some((asset) => asset.state === 'uploaded' && asset.browser_download_url === url)) return;

    for (const label of document.querySelectorAll("[data-version]")) label.textContent = tag;
    for (const link of document.querySelectorAll('[data-download]')) link.href = url;
  } catch {
    // The versioned DMG link still works when the API is unavailable.
  }
}

updateDownload();

const views = document.querySelector('.views');
const viewButtons = views.querySelectorAll('button');
for (const button of viewButtons) {
  button.addEventListener('click', () => {
    for (const choice of viewButtons) {
      choice.setAttribute('aria-pressed', String(choice === button));
      document.getElementById(choice.getAttribute('aria-controls')).hidden = choice !== button;
    }
  });
}
views.hidden = false;

const command = document.querySelector('#install-command');
const copy = document.querySelector('#copy-command');
const result = document.querySelector('#copy-result');
let feedbackTimer;
copy.hidden = false;
copy.addEventListener('click', async () => {
  clearTimeout(feedbackTimer);
  try {
    await navigator.clipboard.writeText(command.textContent);
    result.textContent = translations[locale].copied;
  } catch {
    const range = document.createRange();
    range.selectNodeContents(command);
    const selection = window.getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
    result.textContent = translations[locale].copyManual;
  }
  feedbackTimer = setTimeout(() => { result.textContent = ''; }, 4500);
});

const deck = document.querySelector('.deck');
const record = deck.querySelector('.record');
const palette = deck.querySelector('.palette');
record.disabled = false;
palette.hidden = false;
record.addEventListener('click', () => {
  record.setAttribute('aria-pressed', String(deck.classList.toggle('playing')));
});
for (const sample of palette.children) {
  sample.addEventListener('click', () => {
    deck.dataset.finish = sample.dataset.finish;
    for (const option of palette.children) {
      option.setAttribute('aria-pressed', String(option === sample));
    }
  });
}

const panels = [...document.querySelectorAll('.platform')];
const platformLinks = document.querySelectorAll('.platforms a');
function selectPlatform() {
  const fragment = location.hash.slice(1);
  const platform = panels.find(p => p.id === fragment || p.contains(document.getElementById(fragment))) ?? panels[0];
  for (const panel of panels) {
    panel.hidden = panel !== platform;
    if (panel.hidden) panel.querySelector('video')?.pause();
  }
  for (const link of platformLinks) {
    if (link.hash.slice(1) === platform.id) link.setAttribute('aria-current', 'true');
    else link.removeAttribute('aria-current');
  }
  if (fragment && (fragment === 'homebrew' || fragment === 'install' || fragment === platform.id)) {
    document.querySelector('#install').scrollIntoView();
  }
}
window.addEventListener('hashchange', selectPlatform);
document.querySelectorAll('a[href^="#"]').forEach(link => {
  if (link.hash && ['#mac','#homebrew','#android','#ios','#linux','#install'].includes(link.hash)) {
    link.addEventListener('click', event => {
      if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      if (location.hash !== link.hash) history.pushState(null, '', link.hash);
      selectPlatform();
    });
  }
});
selectPlatform();

// Load YouTube only after the visitor chooses to play the guide.
const guide = document.querySelector('.guide-player a');
guide.addEventListener('click', (event) => {
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  event.preventDefault();
  const frame = document.createElement('iframe');
  const id = new URL(guide.href).searchParams.get('v');
  const language = locale === 'zh-Hans' ? 'zh-CN' : locale;
  frame.title = document.querySelector('#guide-title').textContent;
  frame.allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen';
  frame.allowFullscreen = true;
  frame.referrerPolicy = 'strict-origin-when-cross-origin';
  frame.src = `https://www.youtube-nocookie.com/embed/${id}?autoplay=1&playsinline=1&rel=0&hl=${language}`;
  guide.replaceWith(frame);
  frame.focus({ preventScroll: true });
});
