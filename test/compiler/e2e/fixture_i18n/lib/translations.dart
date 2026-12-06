import 'package:ngx_next/localize.dart' show computeMsgId;

/// Source message → French translation (the messages of `app.dart`, as `ngx extract-i18n`
/// extracts them).
const Map<String, String> frMessages = <String, String>{
  'text': 'texte',
  'Hello {\$INTERPOLATION}!': 'Bonjour {\$INTERPOLATION}!',
  '{\$INTERPOLATION} - {\$INTERPOLATION_1}': '{\$INTERPOLATION_1} : {\$INTERPOLATION} (fr)',
  'Hello {\$START_TAG_SPAN}world{\$CLOSE_TAG_SPAN} and {\$START_TAG_DIV}universe{\$CLOSE_TAG_DIV}!':
      'Bonjour {\$START_TAG_SPAN}monde{\$CLOSE_TAG_SPAN} et {\$START_TAG_DIV}univers{\$CLOSE_TAG_DIV}!',
  'Hello {\$START_BOLD_TEXT}my{\$CLOSE_BOLD_TEXT}{\$START_TAG_SPAN}world{\$CLOSE_TAG_SPAN}':
      'Bonjour {\$START_TAG_SPAN}monde{\$CLOSE_TAG_SPAN}',
  'Hi {\$START_TAG_SPAN}world{\$CLOSE_TAG_SPAN} and {\$START_TAG_DIV}universe{\$CLOSE_TAG_DIV}!':
      'Salut {\$START_TAG_DIV}univers{\$CLOSE_TAG_DIV} et {\$START_TAG_SPAN}monde{\$CLOSE_TAG_SPAN}!',
  'Content: {\$START_TAG_DIV}before{\$START_TAG_SPAN}middle{\$CLOSE_TAG_SPAN}after{\$CLOSE_TAG_DIV}!':
      'Contenu: {\$START_TAG_DIV}avant{\$START_TAG_SPAN}milieu{\$CLOSE_TAG_SPAN}après{\$CLOSE_TAG_DIV}!',
  'trad {\$INTERPOLATION}': 'traduction {\$INTERPOLATION}',
  'start {\$INTERPOLATION} middle {\$INTERPOLATION_1} end': 'start {\$INTERPOLATION_1} middle {\$INTERPOLATION} end',
  '{\$START_TAG_SPAN}trad{\$CLOSE_TAG_SPAN}{\$START_TAG_DIV}{\$CLOSE_TAG_DIV}{\$START_PARAGRAPH}{\$CLOSE_PARAGRAPH}':
      '{\$START_PARAGRAPH}{\$CLOSE_PARAGRAPH}{\$START_TAG_SPAN}traduction{\$CLOSE_TAG_SPAN}',
  'Hello {\$INTERPOLATION}': 'Bonjour {\$INTERPOLATION}',
  'Content: {\$START_BLOCK_IF}before{\$START_TAG_SPAN}zero{\$CLOSE_TAG_SPAN}after'
          '{\$CLOSE_BLOCK_IF}{\$START_BLOCK_ELSE_IF}before{\$START_TAG_DIV}one{\$CLOSE_TAG_DIV}'
          'after{\$CLOSE_BLOCK_ELSE_IF}{\$START_BLOCK_ELSE}before{\$START_TAG_BUTTON}'
          'otherwise{\$CLOSE_TAG_BUTTON}after{\$CLOSE_BLOCK_ELSE}!':
      'Contenido: {\$START_BLOCK_IF}antes{\$START_TAG_SPAN}cero{\$CLOSE_TAG_SPAN}después'
          '{\$CLOSE_BLOCK_IF}{\$START_BLOCK_ELSE_IF}antes{\$START_TAG_DIV}uno{\$CLOSE_TAG_DIV}'
          'después{\$CLOSE_BLOCK_ELSE_IF}{\$START_BLOCK_ELSE}antes{\$START_TAG_BUTTON}'
          'si no{\$CLOSE_TAG_BUTTON}después{\$CLOSE_BLOCK_ELSE}!',
  'Content: {\$START_BLOCK_CASE}before{\$START_TAG_SPAN}zero{\$CLOSE_TAG_SPAN}after'
          '{\$CLOSE_BLOCK_CASE}{\$START_BLOCK_CASE_1}before{\$START_TAG_DIV}one'
          '{\$CLOSE_TAG_DIV}after{\$CLOSE_BLOCK_CASE}{\$START_BLOCK_DEFAULT}before'
          '{\$START_TAG_BUTTON}otherwise{\$CLOSE_TAG_BUTTON}after{\$CLOSE_BLOCK_DEFAULT}':
      'Contenido: {\$START_BLOCK_CASE}antes{\$START_TAG_SPAN}cero{\$CLOSE_TAG_SPAN}después'
          '{\$CLOSE_BLOCK_CASE}{\$START_BLOCK_CASE_1}antes{\$START_TAG_DIV}uno'
          '{\$CLOSE_TAG_DIV}después{\$CLOSE_BLOCK_CASE}{\$START_BLOCK_DEFAULT}antes'
          '{\$START_TAG_BUTTON}si no{\$CLOSE_TAG_BUTTON}después{\$CLOSE_BLOCK_DEFAULT}',
  'Content: {\$START_BLOCK_FOR}before{\$START_TAG_SPAN}'
          'middle{\$CLOSE_TAG_SPAN}after{\$CLOSE_BLOCK_FOR}{\$START_BLOCK_EMPTY}'
          'before{\$START_TAG_DIV}empty{\$CLOSE_TAG_DIV}after{\$CLOSE_BLOCK_EMPTY}!':
      'Contenido: {\$START_BLOCK_FOR}antes{\$START_TAG_SPAN}'
          'medio{\$CLOSE_TAG_SPAN}después{\$CLOSE_BLOCK_FOR}{\$START_BLOCK_EMPTY}'
          'antes{\$START_TAG_DIV}vacío{\$CLOSE_TAG_DIV}después{\$CLOSE_BLOCK_EMPTY}!',
  'Content: {\$START_BLOCK_DEFER}before{\$START_TAG_SPAN}middle'
          '{\$CLOSE_TAG_SPAN}after{\$CLOSE_BLOCK_DEFER}{\$START_BLOCK_PLACEHOLDER}before'
          '{\$START_TAG_DIV}placeholder{\$CLOSE_TAG_DIV}after{\$CLOSE_BLOCK_PLACEHOLDER}!':
      'Contenido: {\$START_BLOCK_DEFER}before{\$START_TAG_SPAN}medio'
          '{\$CLOSE_TAG_SPAN}after{\$CLOSE_BLOCK_DEFER}{\$START_BLOCK_PLACEHOLDER}before'
          '{\$START_TAG_DIV}marcador de posición{\$CLOSE_TAG_DIV}after{\$CLOSE_BLOCK_PLACEHOLDER}!',
  '{VAR_SELECT, select, 10 {ten} 20 {twenty} other {other}}': '{VAR_SELECT, select, 10 {dix} 20 {vingt} other {autre}}',
  '{VAR_PLURAL, plural, =0 {no {START_BOLD_TEXT}emails{CLOSE_BOLD_TEXT}!} =1 {one {START_ITALIC_TEXT}email'
          '{CLOSE_ITALIC_TEXT}} other {{INTERPOLATION} {START_TAG_SPAN}emails{CLOSE_TAG_SPAN}}}':
      '{VAR_PLURAL, plural, =0 {aucun {START_BOLD_TEXT}email{CLOSE_BOLD_TEXT}!} =1 {un {START_ITALIC_TEXT}email'
          '{CLOSE_ITALIC_TEXT}} other {{INTERPOLATION} {START_TAG_SPAN}emails{CLOSE_TAG_SPAN}}}',
  '{VAR_SELECT, select, other {({INTERPOLATION})}}': '{VAR_SELECT, select, other {[{INTERPOLATION}]}}',
  '{\$ICU} - {\$ICU_1}': '{\$ICU_1} / {\$ICU}',
  '{VAR_PLURAL, plural, =0 {zero} other {{INTERPOLATION} {VAR_SELECT, select, cat {cats} dog {dogs} other '
          '{animals}}!}}':
      '{VAR_PLURAL, plural, =0 {zéro} other {{INTERPOLATION} {VAR_SELECT, select, cat {chats} dog {chiens} other '
          '{animaux}}!}}',
  '{\$START_TAG_SPAN}{\$ICU}{\$CLOSE_TAG_SPAN}': '{\$START_TAG_SPAN}{\$ICU}{\$CLOSE_TAG_SPAN}',
  'Hello': 'Bonjour',
  'a {\$INTERPOLATION} b': 'A {\$INTERPOLATION} B',
  'Hello {\$START_BOLD_TEXT}{\$INTERPOLATION}{\$CLOSE_BOLD_TEXT}!':
      'Bonjour {\$START_BOLD_TEXT}{\$INTERPOLATION}{\$CLOSE_BOLD_TEXT} !',
  'Text {\$START_BOLD_TEXT}bold{\$CLOSE_BOLD_TEXT}{\$START_ITALIC_TEXT}italic{\$CLOSE_ITALIC_TEXT}':
      '{\$START_ITALIC_TEXT}italique{\$CLOSE_ITALIC_TEXT} Texte {\$START_BOLD_TEXT}gras{\$CLOSE_BOLD_TEXT}',
  '{VAR_PLURAL, plural, =1 {{START_BOLD_TEXT}one{CLOSE_BOLD_TEXT}} =2 {{START_ITALIC_TEXT}two{CLOSE_ITALIC_TEXT}}}':
      '{VAR_PLURAL, plural, =1 {{START_BOLD_TEXT}un{CLOSE_BOLD_TEXT}} =2 {{START_ITALIC_TEXT}deux{CLOSE_ITALIC_TEXT}}}',
  '{\$START_BLOCK_FOR}{\$START_LIST_ITEM}{\$ICU},{\$CLOSE_LIST_ITEM}{\$CLOSE_BLOCK_FOR}':
      '{\$START_BLOCK_FOR}{\$START_LIST_ITEM}{\$ICU};{\$CLOSE_LIST_ITEM}{\$CLOSE_BLOCK_FOR}',
  '{VAR_PLURAL, plural, =1 {{START_LINK}link{CLOSE_LINK}} other {{START_TAG_SPAN}{INTERPOLATION}{CLOSE_TAG_SPAN}}}':
      '{VAR_PLURAL, plural, =1 {{START_LINK}lien{CLOSE_LINK}} other {{START_TAG_SPAN}{INTERPOLATION}!{CLOSE_TAG_SPAN}}}',
  'Will be {\$START_BOLD_TEXT}empty{\$CLOSE_BOLD_TEXT}': '',
  '{VAR_PLURAL, plural, =0 {no email} =one {one email} =few {a few emails} =other {lots of emails}}':
      '{VAR_PLURAL, plural, =0 {aucun e-mail} =one {un e-mail} =few {quelques e-mails} =other {beaucoup d’e-mails}}',
  'Content: {\$START_BLOCK_BOUNDARY}before{\$START_TAG_SPAN}{\$INTERPOLATION}{\$CLOSE_TAG_SPAN}after'
          '{\$CLOSE_BLOCK_BOUNDARY}{\$START_BLOCK_ERROR}before{\$START_BOLD_TEXT}failed{\$CLOSE_BOLD_TEXT}'
          'after{\$CLOSE_BLOCK_ERROR}!':
      'Contenu: {\$START_BLOCK_BOUNDARY}avant{\$START_TAG_SPAN}{\$INTERPOLATION}{\$CLOSE_TAG_SPAN}après'
          '{\$CLOSE_BLOCK_BOUNDARY}{\$START_BLOCK_ERROR}avant{\$START_BOLD_TEXT}échec{\$CLOSE_BOLD_TEXT}'
          'après{\$CLOSE_BLOCK_ERROR}!',
};

/// Translations of the messages with a custom id.
const Map<String, String> frById = <String, String>{
  'idA': '{VAR_SELECT, select, 1 {un (select)} 2 {deux (select)}}',
  'idB': '{VAR_PLURAL, plural, =1 {un (plural)} =2 {deux (plural)}}',
};

/// The French translations by message id (`loadTranslations` input).
Map<String, String> frTranslations() => {
      for (final e in frMessages.entries) computeMsgId(e.key): e.value,
      ...frById,
    };
