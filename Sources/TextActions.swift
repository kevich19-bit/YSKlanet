import Foundation

enum DraftAction:String,CaseIterable,Identifiable {
    case straighten,compact,lines,unique,alphabet,list,uppercase,lowercase,tracking
    var id:String {rawValue}
    func title(_ ru:Bool)->String {
        switch self {
        case .straighten:ru ? "Убрать лишние пробелы":"Trim whitespace"
        case .compact:ru ? "Собрать в одну строку":"Join as one line"
        case .lines:ru ? "Убрать пустые строки":"Remove empty lines"
        case .unique:ru ? "Убрать повторения строк":"Remove duplicate lines"
        case .alphabet:ru ? "По алфавиту":"Sort lines"
        case .list:ru ? "Сделать чек-лист":"Make a checklist"
        case .uppercase:ru ? "В ПРОПИСНЫЕ":"UPPERCASE"
        case .lowercase:ru ? "в строчные":"lowercase"
        case .tracking:ru ? "Убрать UTM из ссылки":"Remove tracking parameters"
        }
    }
    func apply(_ original:String)->String? {
        guard original.utf8.count<=65_536,!original.contains("\0") else {return nil}
        let input=original.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        let rows=input.components(separatedBy:"\n")
        let value:String
        switch self {
        case .straighten:
            value=rows.map{$0.split(whereSeparator:\.isWhitespace).joined(separator:" ")}.joined(separator:"\n")
        case .compact:value=input.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        case .lines:value=rows.filter{!$0.trimmingCharacters(in:.whitespaces).isEmpty}.joined(separator:"\n")
        case .unique:
            var used=Set<String>()
            value=rows.filter{used.insert($0).inserted}.joined(separator:"\n")
        case .alphabet:
            guard rows.count<=4000 else {return nil}
            value=rows.sorted{$0.localizedStandardCompare($1) == .orderedAscending}.joined(separator:"\n")
        case .list:
            value=rows.map{line in
                let t=line.trimmingCharacters(in:.whitespaces)
                return t.isEmpty || t.hasPrefix("- [") ? t:"- [ ] "+t
            }.joined(separator:"\n")
        case .uppercase:value=input.uppercased()
        case .lowercase:value=input.lowercased()
        case .tracking:
            guard input.utf8.count<=8192,!input.contains(where:\.isWhitespace),
                  var url=URLComponents(string:input),let scheme=url.scheme?.lowercased(),["http","https"].contains(scheme),
                  url.user==nil,url.password==nil,let domain=url.host,!domain.isEmpty,
                  let args=url.percentEncodedQuery else {return nil}
            let kept=args.split(separator:"&",omittingEmptySubsequences:false).filter {item in
                let raw=String(item.prefix(while:{$0 != "="}))
                let key=(raw.removingPercentEncoding ?? raw).lowercased()
                return !key.hasPrefix("utm_") && !["gclid","fbclid","yclid","msclkid","igshid"].contains(key)
            }
            url.percentEncodedQuery=kept.isEmpty ? nil:kept.joined(separator:"&")
            guard let clean=url.string else {return nil}
            value=clean
        }
        guard !value.isEmpty,value.utf8.count<=65_536,value != original else {return nil}
        return value
    }
}

enum TextStarter:String,CaseIterable,Identifiable {
    case notes,shotlist,release,subtitles,webCaptions
    var id:String {rawValue}
    var suffix:String {
        switch self {case .notes,.shotlist,.release:"md";case .subtitles:"srt";case .webCaptions:"vtt"}
    }
    func name(_ ru:Bool)->String {
        switch self {
        case .notes:ru ? "Заметка проекта":"Project note"
        case .shotlist:ru ? "План съёмки":"Shot list"
        case .release:ru ? "Проверка экспорта":"Export review"
        case .subtitles:"SRT"
        case .webCaptions:"WebVTT"
        }
    }
    func draft(_ project:String,ru:Bool)->String {
        let heading="# "+String(project.prefix(100))+"\n\n"
        switch self {
        case .notes:return heading+(ru ? "## Решение\n\n\n## Следующий шаг\n\n- [ ] ":"## Decision\n\n\n## Next step\n\n- [ ] ")
        case .shotlist:return heading+(ru ? "| Таймкод | Кадр | Звук |\n":"| Time | Picture | Audio |\n")+"| --- | --- | --- |\n| 00:00 |  |  |\n| 00:05 |  |  |\n"
        case .release:return heading+(ru ? "- [ ] Сверить длительность\n- [ ] Проверить титры и звук\n- [ ] Открыть готовую копию":"- [ ] Verify runtime\n- [ ] Check captions and sound\n- [ ] Open the finished copy")
        case .subtitles:return "1\n00:00:00,000 --> 00:00:03,000\n"+(ru ? "Первая строка":"First caption")+"\n\n"
        case .webCaptions:return "WEBVTT\n\n00:00:00.000 --> 00:00:03.000\n"+(ru ? "Первая строка":"First caption")+"\n\n"
        }
    }
}
