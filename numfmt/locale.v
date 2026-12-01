module numfmt

// Locale controls decimal/thousands separators and month/weekday names when
// rendering Excel number and date format codes.
pub struct Locale {
pub:
	code         string
	decimal      string = '.'
	thousands    string = ','
	months       []string
	months_short []string
	days         []string
	days_short   []string
}

pub fn locale_en_us() Locale {
	return Locale{
		code:         'en-US'
		decimal:      '.'
		thousands:    ','
		months:       ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
			'September', 'October', 'November', 'December']
		months_short: ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov',
			'Dec']
		days:         ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
		days_short:   ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
	}
}

pub fn locale_de_de() Locale {
	return Locale{
		code:         'de-DE'
		decimal:      ','
		thousands:    '.'
		months:       ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August',
			'September', 'Oktober', 'November', 'Dezember']
		months_short: ['Jan', 'Feb', 'Mrz', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov',
			'Dez']
		days:         ['Sonntag', 'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag',
			'Samstag']
		days_short:   ['So', 'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa']
	}
}

pub fn locale_fr_fr() Locale {
	return Locale{
		code:         'fr-FR'
		decimal:      ','
		thousands:    ' '
		months:       ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août',
			'septembre', 'octobre', 'novembre', 'décembre']
		months_short: ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.',
			'oct.', 'nov.', 'déc.']
		days:         ['dimanche', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi']
		days_short:   ['dim.', 'lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.']
	}
}

pub fn locale_es_es() Locale {
	return Locale{
		code:         'es-ES'
		decimal:      ','
		thousands:    '.'
		months:       ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto',
			'septiembre', 'octubre', 'noviembre', 'diciembre']
		months_short: ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov',
			'dic']
		days:         ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado']
		days_short:   ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb']
	}
}

pub fn locale_it_it() Locale {
	return Locale{
		code:         'it-IT'
		decimal:      ','
		thousands:    '.'
		months:       ['gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio',
			'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre']
		months_short: ['gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov',
			'dic']
		days:         ['domenica', 'lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato']
		days_short:   ['dom', 'lun', 'mar', 'mer', 'gio', 'ven', 'sab']
	}
}

pub fn locale_pt_br() Locale {
	return Locale{
		code:         'pt-BR'
		decimal:      ','
		thousands:    '.'
		months:       ['janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', 'julho', 'agosto',
			'setembro', 'outubro', 'novembro', 'dezembro']
		months_short: ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov',
			'dez']
		days:         ['domingo', 'segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira',
			'sexta-feira', 'sábado']
		days_short:   ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb']
	}
}

pub fn locale_ja_jp() Locale {
	return Locale{
		code:         'ja-JP'
		decimal:      '.'
		thousands:    ','
		months:       ['1月', '2月', '3月', '4月', '5月', '6月', '7月', '8月', '9月', '10月', '11月',
			'12月']
		months_short: ['1月', '2月', '3月', '4月', '5月', '6月', '7月', '8月', '9月', '10月', '11月',
			'12月']
		days:         ['日曜日', '月曜日', '火曜日', '水曜日', '木曜日', '金曜日', '土曜日']
		days_short:   ['日', '月', '火', '水', '木', '金', '土']
	}
}

pub fn locale_zh_cn() Locale {
	return Locale{
		code:         'zh-CN'
		decimal:      '.'
		thousands:    ','
		months:       ['一月', '二月', '三月', '四月', '五月', '六月', '七月', '八月', '九月', '十月',
			'十一月', '十二月']
		months_short: ['1月', '2月', '3月', '4月', '5月', '6月', '7月', '8月', '9月', '10月', '11月',
			'12月']
		days:         ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六']
		days_short:   ['日', '一', '二', '三', '四', '五', '六']
	}
}

// locale_by_code returns a built-in Locale for common BCP-47 tags ("de-DE",
// "fr-FR", "es-ES", "it-IT", "pt-BR", "ja-JP", "zh-CN", "en-US").
pub fn locale_by_code(code string) Locale {
	return match code.to_lower().replace('_', '-') {
		'de', 'de-de', 'de-at', 'de-ch' { locale_de_de() }
		'fr', 'fr-fr', 'fr-ca' { locale_fr_fr() }
		'es', 'es-es' { locale_es_es() }
		'it', 'it-it' { locale_it_it() }
		'pt', 'pt-br', 'pt-pt' { locale_pt_br() }
		'ja', 'ja-jp' { locale_ja_jp() }
		'zh', 'zh-cn', 'zh-hans' { locale_zh_cn() }
		else { locale_en_us() }
	}
}
