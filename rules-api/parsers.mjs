import { createHash } from 'node:crypto';
import { unzipSync } from 'fflate';
import { XMLParser } from 'fast-xml-parser';
import { load as loadHtml } from 'cheerio';
import { GERMANY_URL, BRITAIN_URL, KAZAKHSTAN_URL, POLAND_URL } from './catalog.mjs';
const sha256 = (value) => createHash('sha256').update(value).digest('hex');

function flatten(node) {
  if (typeof node === 'string' || typeof node === 'number') return String(node);
  if (Array.isArray(node)) return node.map(flatten).filter(Boolean).join(' ');
  if (!node || typeof node !== 'object') return '';
  return Object.entries(node)
    .filter(([key]) => !key.startsWith('@_'))
    .map(([, value]) => flatten(value))
    .filter(Boolean)
    .join(' ')
    .replace(/\s+/g, ' ')
    .trim();
}

export function parseGermany(
  zipBytes,
  retrievedAt = new Date().toISOString(),
  lastModified = null,
) {
  let expanded = 0;
  const files = unzipSync(zipBytes, {
    filter: (entry) => {
      if (!entry.name.endsWith('.xml')) return false;
      expanded += entry.originalSize;
      if (expanded > 12_000_000) throw new Error('German XML exceeds expanded size limit');
      return true;
    },
  });
  const xmlEntry = Object.entries(files).find(([name]) => name.endsWith('.xml'));
  if (!xmlEntry) throw new Error('German StVO archive contains no XML');
  const xml = Buffer.from(xmlEntry[1]).toString('utf8');
  const parsed = new XMLParser({ ignoreAttributes: false }).parse(xml);
  const norms = parsed?.dokumente?.norm;
  if (!Array.isArray(norms)) throw new Error('German StVO XML has unexpected structure');
  const section = norms.find((norm) => norm.metadaten?.enbez === '§ 8');
  if (!section) throw new Error('German StVO § 8 not found');
  const paragraphs = section.textdaten?.text?.Content?.P;
  if (!Array.isArray(paragraphs) || paragraphs.length < 2)
    throw new Error('German StVO § 8 is incomplete');
  const opening = flatten(paragraphs[0]['#text']);
  const exceptions = paragraphs[0].DL?.DD;
  const exceptionList = Array.isArray(exceptions)
    ? exceptions.map((item, index) => `${index + 1}. ${flatten(item)}`)
    : [];
  const first = [opening, ...exceptionList].join(' ');
  const second = flatten(paragraphs.find((paragraph) => flatten(paragraph).startsWith('(2)')));
  if (!first.includes('wer von rechts kommt') || !second.includes('unübersichtlich'))
    throw new Error('German StVO § 8 validation failed');
  const roadParagraphs = norms.find((norm) => norm.metadaten?.enbez === '§ 2')?.textdaten?.text
    ?.Content?.P;
  const keepRight = Array.isArray(roadParagraphs)
    ? flatten(roadParagraphs.find((p) => flatten(p).startsWith('(2)')))
    : '';
  if (!keepRight.includes('möglichst weit rechts'))
    throw new Error('German right-hand traffic reference incomplete');
  const turns = norms.find((norm) => norm.metadaten?.enbez === '§ 9')?.textdaten?.text?.Content
    ?.P;
  const turning = Array.isArray(turns)
    ? flatten(turns.find((paragraph) => flatten(paragraph).startsWith('(3)')))
    : '';
  const rows = norms.find((norm) => norm.metadaten?.enbez === 'Anlage 2')?.textdaten?.text
    ?.Content?.table?.tgroup?.tbody?.row;
  const signText = (number) => {
    const row =
      Array.isArray(rows) &&
      rows.find(
        (row) =>
          Array.isArray(row.entry) && flatten(row.entry[1]).startsWith(`Zeichen ${number}`),
      );
    return row ? flatten(row.entry[2]) : '';
  };
  const yieldSign = signText(205),
    stopSign = signText(206),
    stopLine = signText(294);
  if (!stopLine.includes('muss hier anhalten'))
    throw new Error('German stop line reference incomplete');
  if (
    !turning.includes('entgegenkommende Fahrzeuge durchfahren lassen') ||
    !yieldSign.includes('muss Vorfahrt gewähren') ||
    !stopSign.includes('muss anhalten und Vorfahrt gewähren')
  )
    throw new Error('German learning references incomplete');
  const sections = [
    {
      id: 'stvo-2-2',
      title: '§ 2 (2)',
      text: keepRight,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/__2.html',
    },
    {
      id: 'stvo-sign-294',
      title: 'Anlage 2 · Zeichen 294',
      text: stopLine,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/anlage_2.html',
    },
    {
      id: 'stvo-8-1',
      title: '§ 8 (1)',
      text: first,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/__8.html',
    },
    {
      id: 'stvo-8-2',
      title: '§ 8 (2)',
      text: second,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/__8.html',
    },
    {
      id: 'stvo-9-3',
      title: '§ 9 (3)',
      text: turning,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/__9.html',
    },
    {
      id: 'stvo-sign-205',
      title: 'Anlage 2 · Zeichen 205',
      text: yieldSign,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/anlage_2.html',
    },
    {
      id: 'stvo-sign-206',
      title: 'Anlage 2 · Zeichen 206',
      text: stopSign,
      url: 'https://www.gesetze-im-internet.de/stvo_2013/anlage_2.html',
    },
  ].map((section) => ({ ...section, fingerprint: sha256(section.text) }));
  const root = norms[0];
  const revision = root?.metadaten?.standangabe;
  const revisionText = Array.isArray(revision)
    ? revision
        .map((item) => item.standkommentar)
        .filter(Boolean)
        .join('; ')
    : '';
  return {
    country: 'DE',
    title: 'Straßenverkehrs-Ordnung (StVO) · перекрёстки и приоритет',
    sourceName: 'Gesetze im Internet · Bundesministerium der Justiz und Bundesamt für Justiz',
    sourceUrl: 'https://www.gesetze-im-internet.de/stvo_2013/__8.html',
    machineUrl: GERMANY_URL,
    originalLanguage: 'de',
    coverage: 'Федеральные правила StVO',
    retrievedAt,
    sourceUpdatedAt: lastModified,
    revision: revisionText,
    fingerprint: sha256(xml),
    sections,
    attribution:
      'Источник: Gesetze im Internet. Немецкие тексты федерального права доступны для свободного использования.',
  };
}

export function parseBritain(payload, retrievedAt = new Date().toISOString()) {
  if (typeof payload !== 'object' || !payload || typeof payload.details?.body !== 'string')
    throw new Error('GOV.UK Content API has unexpected structure');
  const $ = loadHtml(payload.details.body);
  const heading = $('h3#rule170');
  if (!heading.length) throw new Error('Highway Code rule 170 not found');
  const parts = [];
  for (let next = heading.next(); next.length && !next.is('h2,h3'); next = next.next()) {
    if (next.is('p,ul,ol')) parts.push(next.text().replace(/\s+/g, ' ').trim());
  }
  const text = parts.filter(Boolean).join('\n');
  if (!text.includes('junctions') || !text.includes('give way'))
    throw new Error('Highway Code rule 170 validation failed');
  return {
    country: 'GB',
    title: 'The Highway Code · Rule 170',
    sourceName: 'GOV.UK · Department for Transport',
    sourceUrl: 'https://www.gov.uk/guidance/the-highway-code/using-the-road-159-to-203#rule170',
    machineUrl: BRITAIN_URL,
    originalLanguage: 'en',
    coverage: 'Англия, Шотландия и Уэльс; Северная Ирландия использует отдельный кодекс',
    retrievedAt,
    sourceUpdatedAt: payload.public_updated_at ?? payload.updated_at ?? null,
    revision: payload.title ?? '',
    fingerprint: sha256(payload.details.body),
    sections: [{ id: 'highway-code-170', title: 'Rule 170', text }],
    attribution:
      'Contains public sector information licensed under the Open Government Licence v3.0.',
  };
}

export function parseKazakhstan(payload, retrievedAt = new Date().toISOString()) {
  if (
    payload?.ngr !== 'V2300033003' ||
    payload?.actualVersion !== true ||
    !Array.isArray(payload?.content)
  ) {
    throw new Error('Kazakhstan road rules API has unexpected document or revision');
  }
  const start = payload.index?.find(
    (entry) => entry.title === 'Глава 13. Проезд перекрестков',
  )?.docIndex;
  if (typeof start !== 'number') throw new Error('Kazakhstan road rules chapter 13 not found');
  const end = payload.content.findIndex(
    (entry, index) => index > start && entry.type === 'chapter',
  );
  const chapter = payload.content.slice(start, end < 0 ? undefined : end);
  const pointIndex = chapter.findIndex(
    (entry) => entry.type === 'point' && entry.index === '103',
  );
  if (pointIndex < 0) throw new Error('Kazakhstan road rules point 103 not found');
  const nextPoint = chapter.findIndex(
    (entry, index) => index > pointIndex && entry.type === 'point',
  );
  const paragraphs = chapter
    .slice(pointIndex + 1, nextPoint < 0 ? undefined : nextPoint)
    .filter((entry) => entry.type === 'text' && typeof entry.text === 'string')
    .map((entry) => entry.text);
  if (!paragraphs.join(' ').includes('приближающимся справа'))
    throw new Error('Kazakhstan point 103 validation failed');
  return {
    country: 'KZ',
    title: 'Правила дорожного движения РК · пункт 103',
    sourceName: 'Эталонный контрольный банк НПА РК · law.gov.kz',
    sourceUrl: 'https://adilet.zan.kz/rus/docs/V2300033003',
    machineUrl: KAZAKHSTAN_URL,
    originalLanguage: 'ru',
    coverage: 'Республика Казахстан',
    retrievedAt,
    sourceUpdatedAt: payload.versionDate,
    revision: `Текущая редакция · ${payload.versionDate} · ${payload.versionsCount} редакций`,
    fingerprint: sha256(JSON.stringify(payload.content)),
    sections: [{ id: 'kz-pdd-103', title: 'Пункт 103', text: paragraphs.join('\n') }],
    attribution:
      'Источник: Эталонный контрольный банк нормативных правовых актов Республики Казахстан.',
  };
}

export function parsePoland(payload, retrievedAt = new Date().toISOString()) {
  if (payload?.address !== 'WDU19970980602' || !payload?.inForce || !payload?.references) {
    throw new Error('Poland ELI API has unexpected act or status');
  }
  const consolidations = payload.references['Inf. o tekście jednolitym'];
  if (!Array.isArray(consolidations) || !consolidations.length)
    throw new Error('Poland latest consolidated text reference not found');
  const latest = consolidations
    .map((entry) => entry.id)
    .sort(
      (a, b) =>
        Number(b.split('/')[1]) - Number(a.split('/')[1]) ||
        Number(b.split('/')[2]) - Number(a.split('/')[2]),
    )[0];
  const [publisher, year, position] = latest.split('/');
  return {
    country: 'PL',
    title: 'Prawo o ruchu drogowym',
    sourceName: 'Elektroniczny Dziennik Ustaw · ELI',
    sourceUrl: 'https://eli.gov.pl/eli/DU/1997/602/ogl/pol',
    machineUrl: POLAND_URL,
    originalLanguage: 'pl',
    coverage: 'Республика Польша',
    retrievedAt,
    sourceUpdatedAt: payload.changeDate,
    revision: `Последнее изменение: ${payload.changeDate}; последний опубликованный единый текст: ${latest}`,
    fingerprint: sha256(
      JSON.stringify({
        changeDate: payload.changeDate,
        status: payload.status,
        consolidations,
        amendments: payload.references['Akty zmieniające'],
      }),
    ),
    sections: [],
    latestConsolidationUrl: `https://eli.gov.pl/eli/${publisher}/${year}/${position}/ogl/pol`,
    contentReady: false,
    reviewNote:
      'Единый текст и последующие поправки требуется сверить перед публикацией уроков и тестов.',
    attribution: 'Источник: ELI · Dziennik Ustaw Rzeczypospolitej Polskiej.',
  };
}

// The current Әділет website exposes a same-origin API with a publicly trusted
// certificate. Use its explicit current-version flag, never an arbitrary archive.
export function parseKazakhstanAdilet(payload, retrievedAt = new Date().toISOString()) {
  const document = payload?.document;
  if (
    document?.group_number !== 'V2300033003' ||
    document?.is_actual !== true ||
    document?.is_stub !== false ||
    document?.language !== 'rus' ||
    typeof document?.text_content !== 'string'
  ) {
    throw new Error('Adilet road rules API has unexpected document or revision');
  }
  const $ = loadHtml(document.text_content);
  const paragraphs = $('p,h1,h2,h3')
    .toArray()
    .map((element) => $(element).text().replace(/\s+/g, ' ').trim());
  const start = paragraphs.indexOf('Глава 13. Проезд перекрестков');
  const end = paragraphs.findIndex(
    (text, index) => index > start && text.startsWith('Глава 14.'),
  );
  if (start < 0 || end < 0) throw new Error('Adilet road rules chapter 13 not found');
  const chapter = paragraphs.slice(start + 1, end);
  const point = chapter.findIndex((text) => text.startsWith('103.'));
  if (point < 0) throw new Error('Adilet road rules point 103 not found');
  const next = chapter.findIndex((text, index) => index > point && /^\d+\./.test(text));
  const text = chapter.slice(point, next < 0 ? undefined : next).join('\n');
  if (!text.includes('приближающимся справа') || !text.includes('трамвай имеет преимущество'))
    throw new Error('Adilet point 103 validation failed');
  return {
    country: 'KZ',
    title: 'Правила дорожного движения РК · пункт 103',
    sourceName: 'Информационно-правовая система «Әділет» · Министерство юстиции РК',
    sourceUrl: 'https://adilet.zan.kz/rus/docs/V2300033003',
    machineUrl: 'https://adilet.zan.kz/api/documents/by-ngr/V2300033003?language=rus',
    originalLanguage: 'ru',
    coverage: 'Республика Казахстан',
    retrievedAt,
    // updated_at is a database ingestion timestamp, not a legislative revision date.
    sourceUpdatedAt: null,
    revision: 'Действующая редакция по отметке официального API «Әділет»',
    fingerprint: sha256(document.text_content),
    sections: [{ id: 'kz-pdd-103', title: 'Пункт 103', text }],
    attribution: 'Источник: ИПС «Әділет», нормативный правовой акт V2300033003.',
  };
}
