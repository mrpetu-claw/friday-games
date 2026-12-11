"""Starter pack for Trivia Battle. Each entry: (category, difficulty, question, correct answer, 3 wrong answers).
Run to regenerate supabase/migrations/20261211000013_trivia_starter_pack.sql (options are shuffled deterministically)."""
import random

Q = [
# Geography
("Geography","Easy","What is the capital of Australia?","Canberra",["Sydney","Melbourne","Perth"]),
("Geography","Easy","Which is the longest river in South America?","Amazon",["Paraná","Orinoco","Magdalena"]),
("Geography","Medium","Which country has the most natural lakes?","Canada",["Finland","Russia","Sweden"]),
("Geography","Easy","Mount Kilimanjaro is in which country?","Tanzania",["Kenya","Uganda","Ethiopia"]),
("Geography","Medium","What is the smallest country in the world by area?","Vatican City",["Monaco","San Marino","Liechtenstein"]),
("Geography","Medium","Which desert is the largest hot desert in the world?","Sahara",["Gobi","Kalahari","Arabian"]),
("Geography","Easy","Which ocean lies between Africa and Australia?","Indian Ocean",["Pacific Ocean","Atlantic Ocean","Southern Ocean"]),
("Geography","Medium","What is the capital of Canada?","Ottawa",["Toronto","Montreal","Vancouver"]),
("Geography","Medium","Which European city is built on more than 100 small islands linked by bridges?","Venice",["Amsterdam","Stockholm","Bruges"]),
("Geography","Hard","Which country is home to the city of Timbuktu?","Mali",["Niger","Morocco","Chad"]),
# Science
("Science","Easy","What is the chemical symbol for gold?","Au",["Ag","Go","Gd"]),
("Science","Easy","What gas do plants mainly take in from the air to make food?","Carbon dioxide",["Oxygen","Nitrogen","Hydrogen"]),
("Science","Medium","At sea level, water boils at what temperature in degrees Celsius?","100",["90","110","120"]),
("Science","Medium","Which part of a human cell contains most of its DNA?","Nucleus",["Ribosome","Cell membrane","Cytoplasm"]),
("Science","Easy","What is the hardest natural substance?","Diamond",["Quartz","Granite","Iron"]),
("Science","Medium","What is the most abundant gas in Earth's atmosphere?","Nitrogen",["Oxygen","Carbon dioxide","Argon"]),
("Science","Hard","Which element has the atomic number 1?","Hydrogen",["Helium","Oxygen","Carbon"]),
("Science","Medium","How many bones are in an adult human body?","206",["186","212","256"]),
("Science","Hard","What is the SI unit of electrical resistance?","Ohm",["Volt","Ampere","Watt"]),
("Science","Easy","Which organ pumps blood around the human body?","Heart",["Lungs","Liver","Kidneys"]),
# Nature & animals
("Nature & animals","Easy","What is the largest animal that has ever lived?","Blue whale",["African elephant","Megalodon","Giraffe"]),
("Nature & animals","Easy","How many legs does a spider have?","Eight",["Six","Ten","Twelve"]),
("Nature & animals","Medium","What is a group of crows called?","A murder",["A flock of shadows","A parliament","A gaggle"]),
("Nature & animals","Medium","Which bird is famous for being unable to fly and living mostly in New Zealand?","Kiwi",["Emu","Toucan","Puffin"]),
("Nature & animals","Easy","What do bees collect from flowers to make honey?","Nectar",["Pollen only","Sap","Dew"]),
("Nature & animals","Medium","Which mammal is the only one capable of true powered flight?","Bat",["Flying squirrel","Sugar glider","Colugo"]),
("Nature & animals","Hard","How many hearts does an octopus have?","Three",["One","Two","Four"]),
("Nature & animals","Medium","Which tree produces acorns?","Oak",["Beech","Ash","Chestnut"]),
("Nature & animals","Easy","A tadpole grows up to become what?","Frog",["Newt","Fish","Lizard"]),
("Nature & animals","Hard","What is the fastest land animal over short distances?","Cheetah",["Pronghorn","Lion","Greyhound"]),
# History
("History","Easy","In which year did the Second World War end?","1945",["1944","1946","1939"]),
("History","Medium","Which ancient wonder stood in the city of Alexandria?","The Lighthouse (Pharos)",["The Hanging Gardens","The Colossus","The Great Pyramid"]),
("History","Easy","Who was the first person to walk on the Moon?","Neil Armstrong",["Buzz Aldrin","Yuri Gagarin","Michael Collins"]),
("History","Medium","In which year did the Berlin Wall fall?","1989",["1987","1991","1985"]),
("History","Medium","Which civilisation built Machu Picchu?","The Inca",["The Maya","The Aztecs","The Olmecs"]),
("History","Hard","The Magna Carta was sealed in which year?","1215",["1066","1314","1415"]),
("History","Easy","Which ship sank on its first voyage in 1912 after hitting an iceberg?","Titanic",["Lusitania","Britannic","Queen Mary"]),
("History","Medium","Who painted the ceiling of the Sistine Chapel?","Michelangelo",["Leonardo da Vinci","Raphael","Botticelli"]),
("History","Hard","Which empire was ruled by Suleiman the Magnificent?","The Ottoman Empire",["The Persian Empire","The Mughal Empire","The Byzantine Empire"]),
("History","Medium","In which country did the Industrial Revolution begin?","Great Britain",["Germany","France","The United States"]),
# Food & drink
("Food & drink","Easy","Which country is the origin of the dish paella?","Spain",["Italy","Portugal","Mexico"]),
("Food & drink","Easy","What is the main ingredient in guacamole?","Avocado",["Pea","Cucumber","Lime"]),
("Food & drink","Medium","Which spice is the most expensive by weight?","Saffron",["Vanilla","Cardamom","Cinnamon"]),
("Food & drink","Medium","Mozzarella was traditionally made from the milk of which animal?","Water buffalo",["Goat","Sheep","Cow"]),
("Food & drink","Easy","Which fruit is dried to make raisins?","Grape",["Plum","Fig","Date"]),
("Food & drink","Medium","Which country is the largest producer of coffee in the world?","Brazil",["Colombia","Vietnam","Ethiopia"]),
("Food & drink","Hard","What type of pastry is used to make profiteroles?","Choux",["Puff","Filo","Shortcrust"]),
("Food & drink","Easy","Sushi originally comes from which country?","Japan",["China","Korea","Thailand"]),
("Food & drink","Medium","What is the main ingredient of hummus?","Chickpeas",["Lentils","Broad beans","White beans"]),
("Food & drink","Hard","Which nut is used to make marzipan?","Almond",["Hazelnut","Cashew","Walnut"]),
# Sport
("Sport","Easy","How many players does a football (soccer) team have on the pitch?","11",["10","9","12"]),
("Sport","Easy","In which sport would you perform a slam dunk?","Basketball",["Volleyball","Tennis","Handball"]),
("Sport","Medium","How often are the Summer Olympic Games normally held?","Every four years",["Every two years","Every three years","Every five years"]),
("Sport","Medium","In tennis, what is a score of zero called?","Love",["Nil","Duck","Blank"]),
("Sport","Medium","How long is a marathon, to the nearest kilometre?","42 km",["40 km","45 km","50 km"]),
("Sport","Easy","Which country hosted the first FIFA World Cup in 1930?","Uruguay",["Brazil","Italy","England"]),
("Sport","Hard","How many points is the black ball worth in snooker?","Seven",["Five","Six","Ten"]),
("Sport","Medium","In golf, what is one stroke under par on a hole called?","Birdie",["Eagle","Bogey","Albatross"]),
("Sport","Hard","How many rings are on the Olympic flag?","Five",["Four","Six","Seven"]),
("Sport","Medium","Which sport uses the terms 'try' and 'scrum'?","Rugby",["Cricket","Hockey","Polo"]),
# Words & language
("Words & language","Easy","What is the opposite of 'ancient'?","Modern",["Antique","Historic","Elderly"]),
("Words & language","Easy","What is the official language of Brazil?","Portuguese",["Spanish","Brazilian","French"]),
("Words & language","Medium","What does the Latin phrase 'carpe diem' mean?","Seize the day",["Enjoy the meal","Count the days","Day of rest"]),
("Words & language","Easy","How many letters are in the English alphabet?","26",["24","25","28"]),
("Words & language","Medium","What is a word that reads the same backwards and forwards, like 'level', called?","Palindrome",["Anagram","Homophone","Acronym"]),
("Words & language","Hard","The word 'robot' was first used in a play written in which language?","Czech",["German","Russian","English"]),
("Words & language","Medium","Which word means a fear of spiders?","Arachnophobia",["Agoraphobia","Claustrophobia","Acrophobia"]),
("Words & language","Easy","In the phrase 'break the ice', what are you doing?","Easing an awkward start",["Ending a friendship","Making a mistake","Starting an argument"]),
("Words & language","Hard","What is the traditional plural of 'cactus'?","Cacti",["Cactuses only","Cactae","Cactum"]),
("Words & language","Medium","What does the abbreviation 'e.g.' stand for?","For example",["End of grammar","Especially good","Extra guidance"]),
# Technology
("Technology","Easy","What does 'www' stand for in a web address?","World Wide Web",["World Wide Wire","Web Within Web","Wide World Web"]),
("Technology","Medium","How many bits are in a byte?","Eight",["Four","Sixteen","Ten"]),
("Technology","Medium","What does 'CPU' stand for?","Central Processing Unit",["Computer Power Unit","Core Program Utility","Central Power Unit"]),
("Technology","Easy","Which key on a keyboard is usually used to delete the character to the left of the cursor?","Backspace",["Delete","Escape","Tab"]),
("Technology","Medium","Who is credited with inventing the World Wide Web?","Tim Berners-Lee",["Bill Gates","Steve Jobs","Alan Turing"]),
("Technology","Medium","What does 'PDF' stand for?","Portable Document Format",["Printed Document File","Public Data Form","Personal Document Folder"]),
("Technology","Medium","Which number system do computers use internally?","Binary",["Decimal","Roman","Hexadecimal only"]),
("Technology","Easy","What do you call a short code of letters and numbers that proves you are human on a website?","CAPTCHA",["Cookie","Cache","Plug-in"]),
("Technology","Hard","What does 'HTTP' stand for?","HyperText Transfer Protocol",["High Transfer Text Process","Hyperlink Text Tracking Protocol","Home Tool Transfer Program"]),
("Technology","Medium","Which part of a computer stores data permanently, even when switched off?","Hard drive or SSD",["RAM","CPU cache","Graphics card"]),
# Space
("Space","Easy","Which planet is known as the Red Planet?","Mars",["Jupiter","Venus","Mercury"]),
("Space","Easy","What is the closest star to Earth?","The Sun",["Proxima Centauri","Sirius","Polaris"]),
("Space","Medium","Which is the largest planet in our Solar System?","Jupiter",["Saturn","Neptune","Uranus"]),
("Space","Medium","Roughly how long does light from the Sun take to reach Earth?","About 8 minutes",["About 8 seconds","About 1 hour","About 1 day"]),
("Space","Easy","What is the name of our galaxy?","The Milky Way",["Andromeda","The Whirlpool","The Sombrero"]),
("Space","Medium","Which planet has the most famous ring system?","Saturn",["Jupiter","Uranus","Mars"]),
("Space","Hard","Which planet spins on its side, with its axis tilted almost 98 degrees?","Uranus",["Neptune","Venus","Saturn"]),
("Space","Medium","Who was the first human to travel into space?","Yuri Gagarin",["Neil Armstrong","Alan Shepard","John Glenn"]),
("Space","Hard","Which planet has the shortest year, orbiting the Sun in about 88 days?","Mercury",["Venus","Mars","Earth"]),
("Space","Easy","What do we call a rock from space that lands on Earth?","Meteorite",["Comet","Asteroid belt","Nebula"]),
# Arts & culture
("Arts & culture","Easy","Who painted the Mona Lisa?","Leonardo da Vinci",["Michelangelo","Raphael","Vincent van Gogh"]),
("Arts & culture","Medium","How many keys does a standard piano have?","88",["76","92","100"]),
("Arts & culture","Easy","Which instrument has 'strings', 'bow' and 'chin rest'?","Violin",["Guitar","Harp","Cello"]),
("Arts & culture","Medium","In which city is the Louvre museum?","Paris",["Rome","Madrid","Vienna"]),
("Arts & culture","Medium","Which composer wrote music while almost completely deaf, including his Ninth Symphony?","Beethoven",["Mozart","Bach","Chopin"]),
("Arts & culture","Hard","Which artist is famous for painting water lilies in his garden at Giverny?","Claude Monet",["Paul Cézanne","Edgar Degas","Pierre-Auguste Renoir"]),
("Arts & culture","Easy","How many lines does a traditional haiku have?","Three",["Two","Four","Five"]),
("Arts & culture","Medium","Which playwright wrote 'Romeo and Juliet'?","William Shakespeare",["Christopher Marlowe","Charles Dickens","Oscar Wilde"]),
("Arts & culture","Medium","What are the three primary colours in traditional painting?","Red, yellow and blue",["Red, green and blue","Orange, green and purple","Black, white and red"]),
("Arts & culture","Hard","Which Spanish artist co-founded Cubism with Georges Braque?","Pablo Picasso",["Salvador Dalí","Joan Miró","Francisco Goya"]),
]

if __name__ == '__main__':
    import os
    rnd = random.Random(20261211)
    rows = []
    for cat, diff, q, right, wrong in Q:
        opts = [right] + wrong
        rnd.shuffle(opts)
        esc = lambda s: s.replace("'", "''")
        rows.append("('%s', '%s', '%s', array[%s], %d)" % (esc(cat), diff, esc(q), ', '.join("'%s'" % esc(o) for o in opts), opts.index(right)))
    out = ("-- Trivia Battle starter pack: %d questions, generated by scripts/trivia_pack.py\n"
           "insert into public.trivia_questions (category, difficulty, question, options, correct) values\n" % len(rows)
           + ',\n'.join(rows) + '\non conflict do nothing;\n')
    here = os.path.dirname(os.path.abspath(__file__))
    open(os.path.join(here, '..', 'supabase', 'migrations', '20261211000013_trivia_starter_pack.sql'), 'w').write(out)
    from collections import Counter
    print(len(rows), Counter(c for c, *_ in Q), Counter(r.rsplit(', ', 1)[1] for r in rows))
