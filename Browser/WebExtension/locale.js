"use strict";
const idiaAPI = globalThis.browser ?? globalThis.chrome;
const idiaLanguage = idiaAPI.i18n.getUILanguage().toLowerCase();
const idiaLabel = (zh, en, tw = zh) => !idiaLanguage.startsWith("zh") ? en :
  /tw|hk|mo|hant/.test(idiaLanguage) ? tw : zh;
