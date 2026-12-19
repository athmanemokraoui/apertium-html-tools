import { Config, Mode } from './src/types';

export default {
  defaultLocale: 'eng',
  htmlUrl: '/',
  // The browser reaches APy through the same-origin reverse proxy configured by Render.
  // build.ts may override this URL only while generating the static bundle.
  apyURL: '/apy',

  defaultMode: Mode.Translation,
  enabledModes: new Set([Mode.Translation, Mode.Analysis, Mode.Generation, Mode.Sandbox]),
  translationChaining: true,

  subtitle: 'Kabyle demo',
  subtitleColor: 'rgb(31, 111, 235)',

  stringReplacements: {
    '{{maintainer}}': "<a href='https://github.com/athmanemokraoui' target='_blank' rel='noopener'>Athmane Mokraoui</a>",
    '{{more_languages}}': "<a href='https://github.com/athmanemokraoui/apertium-html-tools' rel='noreferrer' target='_blank'>Source du projet</a>",
  },
  showMoreLanguagesLink: false,
} as Config;
