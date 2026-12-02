#!/usr/bin/env python3
"""Generate the liturgical calendar tables the watch face reads.

Calendar: General Roman Calendar as used in the United States (USCCB), with the
Province of Milwaukee / Diocese of Green Bay transfers: Epiphany, Ascension and
Corpus Christi on Sunday. Shows solemnities, feasts and obligatory memorials;
optional memorials are left out (except the US Day of Prayer for the Unborn).

Sanctoral dates, ranks and colors are taken from romcal's US calendar data
(MIT License, Copyright (c) 2018 Julian Pereira). Display names are shortened
to fit the watch.

Usage:
  liturgy.py generate          write resources/liturgy/liturgy.xml and source/LiturgyData.mc
  liturgy.py dump OUT.json     write the computed calendar for comparison with romcal
  liturgy.py show YYYY-MM-DD   print one day
"""
import datetime as dt
import json
import os
import sys

FIRST_YEAR, LAST_YEAR = 2026, 2036
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Seasons (watch code relies on these numbers)
ADVENT, CHRISTMAS, ORDINARY, LENT, TRIDUUM, EASTER = range(6)
SEASON_NAMES = ["ADVENT", "CHRISTMAS_TIME", "ORDINARY_TIME", "LENT", "PASCHAL_TRIDUUM", "EASTER_TIME"]
# Colors (watch code relies on these numbers)
GREEN, VIOLET, WHITE, RED, ROSE = range(5)
COLOR_NAMES = ["GREEN", "PURPLE", "WHITE", "RED", "ROSE"]
# Flags
OBLIGATION, FAST, ABSTINENCE = 1, 2, 4

# Precedence (General Norms, Table of Liturgical Days); lower wins.
TRIDUUM_1, MAJOR_2, SOLEMNITY_3, LORD_FEAST_5, SUNDAY_6, FEAST_7, PROPER_FEAST_8 = 1, 2, 3, 5, 6, 7, 8
PRIVILEGED_WEEKDAY_9, MEMORIAL_10, PROPER_MEMORIAL_11, OBSERVANCE_11_5, WEEKDAY_13 = 9, 10, 11, 11.5, 13

# key: (month, day, precedence, color, short name). Ranks/dates/colors from romcal US data.
S, LF, F, PF, M, PM = SOLEMNITY_3, LORD_FEAST_5, FEAST_7, PROPER_FEAST_8, MEMORIAL_10, PROPER_MEMORIAL_11
SANCTORAL = {
    "basil_the_great_and_gregory_nazianzen_bishops": (1, 2, M, WHITE, "Sts. Basil & Gregory"),
    "elizabeth_ann_seton_religious": (1, 4, PM, WHITE, "St. Elizabeth Seton"),
    "john_nepomucene_neumann_bishop": (1, 5, PM, WHITE, "St. John Neumann"),
    "anthony_of_egypt_abbot": (1, 17, M, WHITE, "St. Anthony, Abbot"),
    "agnes_of_rome_virgin": (1, 21, M, RED, "St. Agnes"),
    "francis_de_sales_bishop": (1, 24, M, WHITE, "St. Francis de Sales"),
    "conversion_of_saint_paul_the_apostle": (1, 25, F, WHITE, "Conversion of St. Paul"),
    "timothy_of_ephesus_and_titus_of_crete_bishops": (1, 26, M, WHITE, "Sts. Timothy & Titus"),
    "thomas_aquinas_priest": (1, 28, M, WHITE, "St. Thomas Aquinas"),
    "john_bosco_priest": (1, 31, M, WHITE, "St. John Bosco"),
    "presentation_of_the_lord": (2, 2, LF, WHITE, "Presentation of Lord"),
    "agatha_of_sicily_virgin": (2, 5, M, RED, "St. Agatha"),
    "paul_miki_and_companions_martyrs": (2, 6, M, RED, "St. Paul Miki & Co."),
    "scholastica_of_nursia_virgin": (2, 10, M, WHITE, "St. Scholastica"),
    "cyril_constantine_the_philosopher_monk_and_methodius_michael_of_thessaloniki_bishop":
        (2, 14, M, WHITE, "Sts. Cyril & Methodius"),
    "chair_of_saint_peter_the_apostle": (2, 22, F, WHITE, "Chair of St. Peter"),
    "polycarp_of_smyrna_bishop": (2, 23, M, RED, "St. Polycarp"),
    "perpetua_of_carthage_and_felicity_of_carthage_martyrs": (3, 7, M, RED, "Sts. Perpetua & Felicity"),
    "joseph_spouse_of_mary": (3, 19, S, WHITE, "St. Joseph"),
    "annunciation_of_the_lord": (3, 25, S, WHITE, "Annunciation"),
    "john_baptist_de_la_salle_priest": (4, 7, M, WHITE, "St. John B. de la Salle"),
    "stanislaus_of_szczepanow_bishop": (4, 11, M, RED, "St. Stanislaus"),
    "mark_evangelist": (4, 25, F, RED, "St. Mark"),
    "catherine_of_siena_virgin": (4, 29, M, WHITE, "St. Catherine of Siena"),
    "athanasius_of_alexandria_bishop": (5, 2, M, WHITE, "St. Athanasius"),
    "philip_and_james_apostles": (5, 3, F, RED, "Sts. Philip & James"),
    "matthias_apostle": (5, 14, F, RED, "St. Matthias"),
    "philip_neri_priest": (5, 26, M, WHITE, "St. Philip Neri"),
    "visitation_of_mary": (5, 31, F, WHITE, "Visitation"),
    "justin_martyr": (6, 1, M, RED, "St. Justin"),
    "charles_lwanga_and_companions_martyrs": (6, 3, M, RED, "St. Charles Lwanga"),
    "boniface_of_mainz_bishop": (6, 5, M, RED, "St. Boniface"),
    "barnabas_apostle": (6, 11, M, RED, "St. Barnabas"),
    "anthony_of_padua_priest": (6, 13, M, WHITE, "St. Anthony of Padua"),
    "aloysius_gonzaga_religious": (6, 21, M, WHITE, "St. Aloysius Gonzaga"),
    "nativity_of_john_the_baptist": (6, 24, S, WHITE, "Birth of John Baptist"),
    "irenaeus_of_lyon_bishop": (6, 28, M, RED, "St. Irenaeus"),
    "peter_and_paul_apostles": (6, 29, S, RED, "Sts. Peter & Paul"),
    "thomas_apostle": (7, 3, F, RED, "St. Thomas"),
    "benedict_of_nursia_abbot": (7, 11, M, WHITE, "St. Benedict"),
    "kateri_tekakwitha_virgin": (7, 14, PM, WHITE, "St. Kateri Tekakwitha"),
    "bonaventure_of_bagnoregio_bishop": (7, 15, M, WHITE, "St. Bonaventure"),
    "mary_magdalene": (7, 22, F, WHITE, "St. Mary Magdalene"),
    "james_apostle": (7, 25, F, RED, "St. James"),
    "joachim_and_anne_parents_of_mary": (7, 26, M, WHITE, "Sts. Joachim & Anne"),
    "martha_of_bethany_mary_of_bethany_and_lazarus_of_bethany":
        (7, 29, M, WHITE, "Sts. Martha, Mary, Laz."),
    "ignatius_of_loyola_priest": (7, 31, M, WHITE, "St. Ignatius Loyola"),
    "alphonsus_mary_liguori_bishop": (8, 1, M, WHITE, "St. Alphonsus Liguori"),
    "john_mary_vianney_priest": (8, 4, M, WHITE, "St. John Vianney"),
    "transfiguration_of_the_lord": (8, 6, LF, WHITE, "Transfiguration"),
    "dominic_de_guzman_priest": (8, 8, M, WHITE, "St. Dominic"),
    "lawrence_of_rome_deacon": (8, 10, F, RED, "St. Lawrence"),
    "clare_of_assisi_virgin": (8, 11, M, WHITE, "St. Clare"),
    "maximilian_mary_raymund_kolbe_priest": (8, 14, M, RED, "St. Maximilian Kolbe"),
    "assumption_of_the_blessed_virgin_mary": (8, 15, S, WHITE, "Assumption of Mary"),
    "bernard_of_clairvaux_abbot": (8, 20, M, WHITE, "St. Bernard"),
    "pius_x_pope": (8, 21, M, WHITE, "St. Pius X"),
    "queenship_of_the_blessed_virgin_mary": (8, 22, M, WHITE, "Queenship of Mary"),
    "bartholomew_apostle": (8, 24, F, RED, "St. Bartholomew"),
    "monica_of_hippo": (8, 27, M, WHITE, "St. Monica"),
    "augustine_of_hippo_bishop": (8, 28, M, WHITE, "St. Augustine"),
    "passion_of_saint_john_the_baptist": (8, 29, M, RED, "Passion of John Bapt."),
    "gregory_i_the_great_pope": (9, 3, M, WHITE, "St. Gregory the Great"),
    "nativity_of_the_blessed_virgin_mary": (9, 8, F, WHITE, "Nativity of Mary"),
    "peter_claver_priest": (9, 9, PM, WHITE, "St. Peter Claver"),
    "john_chrysostom_bishop": (9, 13, M, WHITE, "St. John Chrysostom"),
    "exaltation_of_the_holy_cross": (9, 14, LF, RED, "Exaltation of Cross"),
    "our_lady_of_sorrows": (9, 15, M, WHITE, "Our Lady of Sorrows"),
    "cornelius_i_pope_and_cyprian_of_carthage_bishop_martyrs":
        (9, 16, M, RED, "Sts. Cornelius & Cyprian"),
    "andrew_kim_tae_gon_priest_paul_chong_ha_sang_and_companions_martyrs":
        (9, 20, M, RED, "Sts. Andrew Kim & Co."),
    "matthew_apostle": (9, 21, F, RED, "St. Matthew"),
    "pius_francesco_forgione_priest": (9, 23, M, WHITE, "St. Padre Pio"),
    "vincent_de_paul_priest": (9, 27, M, WHITE, "St. Vincent de Paul"),
    "michael_gabriel_and_raphael_archangels": (9, 29, F, WHITE, "Archangels"),
    "jerome_of_stridon_priest": (9, 30, M, WHITE, "St. Jerome"),
    "therese_of_the_child_jesus_and_the_holy_face_of_lisieux_virgin":
        (10, 1, M, WHITE, "St. Therese"),
    "holy_guardian_angels": (10, 2, M, WHITE, "Guardian Angels"),
    "francis_of_assisi": (10, 4, M, WHITE, "St. Francis of Assisi"),
    "our_lady_of_the_rosary": (10, 7, M, WHITE, "Our Lady of Rosary"),
    "teresa_of_jesus_of_avila_virgin": (10, 15, M, WHITE, "St. Teresa of Avila"),
    "ignatius_of_antioch_bishop": (10, 17, M, RED, "St. Ignatius Antioch"),
    "luke_evangelist": (10, 18, F, RED, "St. Luke"),
    "john_de_brebeuf_isaac_jogues_priests_and_companions_martyrs":
        (10, 19, PM, RED, "Sts. Jogues & Brebeuf"),
    "simon_and_jude_apostles": (10, 28, F, RED, "Sts. Simon & Jude"),
    "all_saints": (11, 1, S, WHITE, "All Saints"),
    "commemoration_of_all_the_faithful_departed": (11, 2, S, VIOLET, "All Souls"),
    "charles_borromeo_bishop": (11, 4, M, WHITE, "St. Charles Borromeo"),
    "dedication_of_the_lateran_basilica": (11, 9, LF, WHITE, "Lateran Basilica"),
    "leo_i_the_great_pope": (11, 10, M, WHITE, "St. Leo the Great"),
    "martin_of_tours_bishop": (11, 11, M, WHITE, "St. Martin of Tours"),
    "josaphat_kuntsevych_bishop": (11, 12, M, RED, "St. Josaphat"),
    "frances_xavier_cabrini_virgin": (11, 13, PM, WHITE, "St. Frances Cabrini"),
    "elizabeth_of_hungary_religious": (11, 17, M, WHITE, "St. Elizabeth Hungary"),
    "presentation_of_the_blessed_virgin_mary": (11, 21, M, WHITE, "Presentation of Mary"),
    "cecilia_of_rome_virgin": (11, 22, M, RED, "St. Cecilia"),
    "andrew_dung_lac_priest_and_companions_martyrs": (11, 24, M, RED, "St. Andrew Dung-Lac"),
    "andrew_apostle": (11, 30, F, RED, "St. Andrew"),
    "francis_xavier_priest": (12, 3, M, WHITE, "St. Francis Xavier"),
    "ambrose_of_milan_bishop": (12, 7, M, WHITE, "St. Ambrose"),
    "immaculate_conception_of_the_blessed_virgin_mary": (12, 8, S, WHITE, "Immaculate Conception"),
    "our_lady_of_guadalupe": (12, 12, PF, WHITE, "Our Lady of Guadalupe"),
    "lucy_of_syracuse_virgin": (12, 13, M, RED, "St. Lucy"),
    "john_of_the_cross_priest": (12, 14, M, WHITE, "St. John of the Cross"),
    "stephen_the_first_martyr": (12, 26, F, RED, "St. Stephen"),
    "john_apostle": (12, 27, F, WHITE, "St. John, Apostle"),
    "holy_innocents_martyrs": (12, 28, F, RED, "Holy Innocents"),
}

# Celebrations of the Proper of Time and other computed days: key -> (precedence, color, name)
TEMPORAL = {
    "nativity_of_the_lord": (MAJOR_2, WHITE, "Christmas"),
    "holy_family_of_jesus_mary_and_joseph": (LORD_FEAST_5, WHITE, "Holy Family"),
    "mary_mother_of_god": (SOLEMNITY_3, WHITE, "Mary, Mother of God"),
    "epiphany_of_the_lord": (MAJOR_2, WHITE, "Epiphany"),
    "baptism_of_the_lord": (LORD_FEAST_5, WHITE, "Baptism of the Lord"),
    "ash_wednesday": (MAJOR_2, VIOLET, "Ash Wednesday"),
    "palm_sunday_of_the_passion_of_the_lord": (MAJOR_2, RED, "Palm Sunday"),
    "holy_thursday": (MAJOR_2, VIOLET, "Holy Thursday"),
    "friday_of_the_passion_of_the_lord": (TRIDUUM_1, RED, "Good Friday"),
    "holy_saturday": (TRIDUUM_1, VIOLET, "Holy Saturday"),
    "easter_sunday": (TRIDUUM_1, WHITE, "Easter Sunday"),
    "easter_octave": (MAJOR_2, WHITE, "Easter Octave"),
    "divine_mercy_sunday": (MAJOR_2, WHITE, "Divine Mercy Sunday"),
    "ascension_of_the_lord": (MAJOR_2, WHITE, "Ascension"),
    "pentecost_sunday": (MAJOR_2, RED, "Pentecost"),
    "most_holy_trinity": (SOLEMNITY_3, WHITE, "Holy Trinity"),
    "most_holy_body_and_blood_of_christ": (SOLEMNITY_3, WHITE, "Corpus Christi"),
    "most_sacred_heart_of_jesus": (SOLEMNITY_3, WHITE, "Sacred Heart"),
    "our_lord_jesus_christ_king_of_the_universe": (SOLEMNITY_3, WHITE, "Christ the King"),
    "christmas_octave": (PRIVILEGED_WEEKDAY_9, WHITE, "Christmas Octave"),
    "gaudete_sunday": (MAJOR_2, ROSE, "Gaudete Sunday"),
    "laetare_sunday": (MAJOR_2, ROSE, "Laetare Sunday"),
    "immaculate_heart_of_mary": (MEMORIAL_10, WHITE, "Immaculate Heart"),
    "mary_mother_of_the_church": (MEMORIAL_10, WHITE, "Mary, Mother of Church"),
    "day_of_prayer_for_the_legal_protection_of_unborn_children":
        (OBSERVANCE_11_5, VIOLET, "Prayer for the Unborn"),
}

# Optional memorials (US), shown only when the "optional memorials" setting is on.
# (month, day) -> (romcal key of the first listed, color, short name). Same-day pairs share one entry.
OPTIONAL = {
    (1, 3): ("most_holy_name_of_jesus", WHITE, "Holy Name of Jesus"),
    (1, 6): ("andre_bessette_religious", WHITE, "St. Andre Bessette"),
    (1, 7): ("raymond_of_penyafort_priest", WHITE, "St. Raymond Penyafort"),
    (1, 13): ("hilary_of_poitiers_bishop", WHITE, "St. Hilary"),
    (1, 20): ("fabian_i_pope", RED, "Sts. Fabian/Sebastian"),
    (1, 23): ("vincent_of_saragossa_deacon", RED, "St. Vincent/M. Cope"),
    (1, 27): ("angela_merici_virgin", WHITE, "St. Angela Merici"),
    (2, 3): ("blaise_of_sebaste_bishop", RED, "St. Blaise/Ansgar"),
    (2, 8): ("jerome_emiliani", WHITE, "St. Jerome E./Bakhita"),
    (2, 11): ("our_lady_of_lourdes", WHITE, "Our Lady of Lourdes"),
    (2, 17): ("seven_holy_founders_of_the_servite_order", WHITE, "Seven Servite Founders"),
    (2, 21): ("peter_damian_bishop", WHITE, "St. Peter Damian"),
    (2, 27): ("gregory_of_narek_abbot", WHITE, "St. Gregory of Narek"),
    (3, 3): ("katharine_drexel_virgin", WHITE, "St. Katharine Drexel"),
    (3, 4): ("casimir_of_poland", WHITE, "St. Casimir"),
    (3, 8): ("john_of_god_duarte_cidade_religious", WHITE, "St. John of God"),
    (3, 9): ("frances_of_rome_religious", WHITE, "St. Frances of Rome"),
    (3, 17): ("patrick_of_ireland_bishop", WHITE, "St. Patrick"),
    (3, 18): ("cyril_of_jerusalem_bishop", WHITE, "St. Cyril of Jerusalem"),
    (3, 23): ("turibius_of_mogrovejo_bishop", WHITE, "St. Turibius"),
    (4, 2): ("francis_of_paola_hermit", WHITE, "St. Francis of Paola"),
    (4, 4): ("isidore_of_seville_bishop", WHITE, "St. Isidore"),
    (4, 5): ("vincent_ferrer_priest", WHITE, "St. Vincent Ferrer"),
    (4, 13): ("martin_i_pope", RED, "St. Martin I"),
    (4, 21): ("anselm_of_canterbury_bishop", WHITE, "St. Anselm"),
    (4, 23): ("george_of_lydda_martyr", RED, "St. George/Adalbert"),
    (4, 24): ("fidelis_of_sigmaringen_priest", RED, "St. Fidelis"),
    (4, 28): ("peter_chanel_priest", RED, "Sts. P. Chanel/Montfort"),
    (4, 30): ("pius_v_pope", WHITE, "St. Pius V"),
    (5, 1): ("joseph_the_worker", WHITE, "St. Joseph the Worker"),
    (5, 10): ("john_of_avila_priest", WHITE, "St. John Avila/Damien"),
    (5, 12): ("nereus_of_terracina_and_achilleus_of_terracina_martyrs", RED, "Sts. Nereus/Pancras"),
    (5, 13): ("our_lady_of_fatima", WHITE, "Our Lady of Fatima"),
    (5, 15): ("isidore_the_farmer", WHITE, "St. Isidore the Farmer"),
    (5, 18): ("john_i_pope", RED, "St. John I"),
    (5, 20): ("bernardine_of_siena_priest", WHITE, "St. Bernardine"),
    (5, 21): ("christopher_magallanes_priest_and_companions_martyrs", RED, "St. C. Magallanes & Co."),
    (5, 22): ("rita_of_cascia_religious", WHITE, "St. Rita of Cascia"),
    (5, 25): ("bede_the_venerable_priest", WHITE, "St. Bede/Gregory VII"),
    (5, 27): ("augustine_of_canterbury_bishop", WHITE, "St. Augustine Canterb."),
    (5, 29): ("paul_vi_pope", WHITE, "St. Paul VI"),
    (6, 2): ("marcellinus_of_rome_and_peter_the_exorcist_martyrs", RED, "Sts. Marcellinus & Peter"),
    (6, 6): ("norbert_of_xanten_bishop", WHITE, "St. Norbert"),
    (6, 9): ("ephrem_the_syrian_deacon", WHITE, "St. Ephrem"),
    (6, 19): ("romuald_of_ravenna_abbot", WHITE, "St. Romuald"),
    (6, 22): ("paulinus_of_nola_bishop", WHITE, "Sts. Fisher & More"),
    (6, 27): ("cyril_of_alexandria_bishop", WHITE, "St. Cyril of Alexandria"),
    (6, 30): ("first_martyrs_of_the_holy_roman_church", RED, "First Martyrs of Rome"),
    (7, 1): ("junipero_serra_priest", WHITE, "St. Junipero Serra"),
    (7, 4): ("independence_day", WHITE, "Independence Day"),
    (7, 5): ("elizabeth_of_portugal", WHITE, "St. Elizabeth Portugal"),
    (7, 6): ("maria_goretti_virgin", RED, "St. Maria Goretti"),
    (7, 9): ("augustine_zhao_rong_priest_and_companions_martyrs", RED, "St. Augustine Zhao Rong"),
    (7, 13): ("henry_ii_emperor", WHITE, "St. Henry"),
    (7, 16): ("our_lady_of_mount_carmel", WHITE, "Our Lady of Mt. Carmel"),
    (7, 18): ("camillus_de_lellis_priest", WHITE, "St. Camillus"),
    (7, 20): ("apollinaris_of_ravenna_bishop", RED, "St. Apollinaris"),
    (7, 21): ("lawrence_of_brindisi_priest", WHITE, "St. Lawrence Brindisi"),
    (7, 23): ("bridget_of_sweden_religious", WHITE, "St. Bridget"),
    (7, 24): ("sharbel_makhluf_priest", WHITE, "St. Sharbel"),
    (7, 30): ("peter_chrysologus_bishop", WHITE, "St. Peter Chrysologus"),
    (8, 2): ("eusebius_of_vercelli_bishop", WHITE, "St. Eusebius/Eymard"),
    (8, 5): ("dedication_of_the_basilica_of_saint_mary_major", WHITE, "St. Mary Major"),
    (8, 7): ("sixtus_ii_pope_and_companions_martyrs", RED, "St. Sixtus II/Cajetan"),
    (8, 9): ("teresa_benedicta_of_the_cross_stein_virgin", RED, "St. Teresa Benedicta"),
    (8, 12): ("jane_frances_de_chantal_religious", WHITE, "St. Jane de Chantal"),
    (8, 13): ("pontian_i_pope_and_hippolytus_of_rome_priest", RED, "Sts. Pontian/Hippolytus"),
    (8, 16): ("stephen_i_of_hungary", WHITE, "St. Stephen of Hungary"),
    (8, 19): ("john_eudes_priest", WHITE, "St. John Eudes"),
    (8, 23): ("rose_of_lima_virgin", WHITE, "St. Rose of Lima"),
    (8, 25): ("louis_ix_of_france", WHITE, "St. Louis/Calasanz"),
    (9, 5): ("teresa_of_calcutta_virgin", WHITE, "St. Teresa of Calcutta"),
    (9, 12): ("most_holy_name_of_mary", WHITE, "Holy Name of Mary"),
    (9, 17): ("hildegard_of_bingen_abbess", WHITE, "St. Hildegard/Bellarmine"),
    (9, 19): ("januarius_i_of_benevento_bishop", RED, "St. Januarius"),
    (9, 26): ("cosmas_of_cilicia_and_damian_of_cilicia_martyrs", RED, "Sts. Cosmas & Damian"),
    (9, 28): ("wenceslaus_i_of_bohemia_martyr", RED, "St. Wenceslaus/L. Ruiz"),
    (10, 5): ("faustina_kowalska_virgin", WHITE, "St. Faustina"),
    (10, 6): ("bruno_of_cologne_priest", WHITE, "St. Bruno"),
    (10, 9): ("denis_of_paris_bishop_and_companions_martyrs", RED, "St. Denis/J.H. Newman"),
    (10, 11): ("john_xxiii_pope", WHITE, "St. John XXIII"),
    (10, 14): ("callistus_i_pope", RED, "St. Callistus I"),
    (10, 16): ("hedwig_of_silesia_religious", WHITE, "St. Hedwig/M.M. Alacoque"),
    (10, 20): ("paul_of_the_cross_priest", WHITE, "St. Paul of the Cross"),
    (10, 22): ("john_paul_ii_pope", WHITE, "St. John Paul II"),
    (10, 23): ("john_of_capistrano_priest", WHITE, "St. John Capistrano"),
    (10, 24): ("anthony_mary_claret_bishop", WHITE, "St. Anthony M. Claret"),
    (11, 3): ("martin_de_porres_religious", WHITE, "St. Martin de Porres"),
    (11, 15): ("albert_the_great_bishop", WHITE, "St. Albert the Great"),
    (11, 16): ("margaret_of_scotland", WHITE, "St. Margaret/Gertrude"),
    (11, 18): ("dedication_of_the_basilicas_of_saints_peter_and_paul_apostles", WHITE,
               "Basilicas Peter & Paul"),
    (11, 23): ("clement_i_pope", RED, "St. Clement/Bl. M. Pro"),
    (11, 25): ("catherine_of_alexandria_virgin", RED, "St. Catherine Alexandria"),
    (12, 4): ("john_damascene_priest", WHITE, "St. John Damascene"),
    (12, 6): ("nicholas_of_myra_bishop", WHITE, "St. Nicholas"),
    (12, 9): ("juan_diego_cuauhtlatoatzin", WHITE, "St. Juan Diego"),
    (12, 10): ("our_lady_of_loreto", WHITE, "Our Lady of Loreto"),
    (12, 11): ("damasus_i_pope", WHITE, "St. Damasus I"),
    (12, 21): ("peter_canisius_priest", WHITE, "St. Peter Canisius"),
    (12, 23): ("john_of_kanty_priest", WHITE, "St. John of Kanty"),
    (12, 29): ("thomas_becket_bishop", RED, "St. Thomas Becket"),
    (12, 31): ("sylvester_i_pope", WHITE, "St. Sylvester I"),
}

DAY = dt.timedelta(days=1)


def easter(y):
    a, b, c = y % 19, y // 100, y % 100
    d, e = b // 4, b % 4
    f = (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i, k = c // 4, c % 4
    l_ = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l_) // 451
    month = (h + l_ - 7 * m + 114) // 31
    day = (h + l_ - 7 * m + 114) % 31 + 1
    return dt.date(y, month, day)


def sun0(d):
    """Day of week with Sunday = 0."""
    return (d.weekday() + 1) % 7


def sunday_on_or_before(d):
    return d - sun0(d) * DAY


def advent1(y):
    xmas = dt.date(y, 12, 25)
    return xmas - (sun0(xmas) or 7) * DAY - 21 * DAY


class Year:
    """Key dates of civil year y."""

    def __init__(self, y):
        self.y = y
        e = self.easter = easter(y)
        self.ash = e - 46 * DAY
        self.lent1 = e - 42 * DAY
        self.palm = e - 7 * DAY
        self.holy_thu = e - 3 * DAY
        self.divine_mercy = e + 7 * DAY
        self.ascension = e + 42 * DAY          # transferred to Sunday
        self.pentecost = e + 49 * DAY
        self.advent1 = advent1(y)
        self.christ_king = self.advent1 - 7 * DAY
        # Epiphany: Sunday between Jan 2 and Jan 8.
        jan2 = dt.date(y, 1, 2)
        self.epiphany = jan2 + ((7 - sun0(jan2)) % 7) * DAY
        # Baptism: Sunday after Epiphany, or Monday when Epiphany is Jan 7 or 8.
        self.baptism = self.epiphany + (DAY if self.epiphany.day >= 7 else 7 * DAY)
        # Holy Family: Sunday in the Christmas octave, else Dec 30.
        dec26 = dt.date(y, 12, 26)
        hf = dec26 + ((7 - sun0(dec26)) % 7) * DAY
        self.holy_family = hf if hf.day <= 31 and hf.month == 12 else dt.date(y, 12, 30)


def temporal(d, Y):
    """(season, week, precedence, color, celebration key or None) for date d."""
    e = Y.easter
    if d >= Y.advent1 and d < dt.date(d.year, 12, 25):
        week = 1 + (sunday_on_or_before(d) - Y.advent1).days // 7
        if sun0(d) == 0:
            if week == 3:
                return ADVENT, week, MAJOR_2, ROSE, "gaudete_sunday"
            return ADVENT, week, MAJOR_2, VIOLET, None
        prec = PRIVILEGED_WEEKDAY_9 if d.day >= 17 and d.month == 12 else WEEKDAY_13
        return ADVENT, week, prec, VIOLET, None
    if d.month == 12 and d.day >= 25:
        if d.day == 25:
            return CHRISTMAS, 0, MAJOR_2, WHITE, "nativity_of_the_lord"
        if d == Y.holy_family:
            return CHRISTMAS, 0, LORD_FEAST_5, WHITE, "holy_family_of_jesus_mary_and_joseph"
        return CHRISTMAS, 0, PRIVILEGED_WEEKDAY_9, WHITE, "christmas_octave"
    if d <= Y.baptism:
        if d.day == 1 and d.month == 1:
            return CHRISTMAS, 0, SOLEMNITY_3, WHITE, "mary_mother_of_god"
        if d == Y.epiphany:
            return CHRISTMAS, 0, MAJOR_2, WHITE, "epiphany_of_the_lord"
        if d == Y.baptism:
            return CHRISTMAS, 0, LORD_FEAST_5, WHITE, "baptism_of_the_lord"
        return CHRISTMAS, 0, SUNDAY_6 if sun0(d) == 0 else WEEKDAY_13, WHITE, None
    if d < Y.ash:
        week = 1 + (sunday_on_or_before(d) - sunday_on_or_before(Y.baptism)).days // 7
        return ORDINARY, week, SUNDAY_6 if sun0(d) == 0 else WEEKDAY_13, GREEN, None
    if d < Y.palm:
        week = 0 if d < Y.lent1 else 1 + (sunday_on_or_before(d) - Y.lent1).days // 7
        if d == Y.ash:
            return LENT, 0, MAJOR_2, VIOLET, "ash_wednesday"
        if sun0(d) == 0:
            if week == 4:
                return LENT, week, MAJOR_2, ROSE, "laetare_sunday"
            return LENT, week, MAJOR_2, VIOLET, None
        return LENT, week, PRIVILEGED_WEEKDAY_9, VIOLET, None
    if d <= Y.holy_thu:
        if d == Y.holy_thu:
            return LENT, 6, MAJOR_2, VIOLET, "holy_thursday"   # Triduum begins at the evening Mass
        if d == Y.palm:
            return LENT, 6, MAJOR_2, RED, "palm_sunday_of_the_passion_of_the_lord"
        return LENT, 6, MAJOR_2, VIOLET, None
    if d < e:
        key = {1: "friday_of_the_passion_of_the_lord", 2: "holy_saturday"}[(d - Y.holy_thu).days]
        return (TRIDUUM, 0) + TEMPORAL[key][:2] + (key,)
    if d <= Y.pentecost:
        week = 1 + (sunday_on_or_before(d) - e).days // 7
        if d == e:
            return EASTER, 1, TRIDUUM_1, WHITE, "easter_sunday"
        if d < Y.divine_mercy:
            return EASTER, 1, MAJOR_2, WHITE, "easter_octave"
        for key, when in (("divine_mercy_sunday", Y.divine_mercy), ("ascension_of_the_lord", Y.ascension),
                          ("pentecost_sunday", Y.pentecost)):
            if d == when:
                return (EASTER, week) + TEMPORAL[key][:2] + (key,)
        return EASTER, week, MAJOR_2 if sun0(d) == 0 else WEEKDAY_13, WHITE, None
    # Ordinary Time after Pentecost: numbered back from Christ the King (week 34).
    week = 34 - (Y.christ_king - sunday_on_or_before(d)).days // 7
    for key, when in (("most_holy_trinity", e + 56 * DAY), ("most_holy_body_and_blood_of_christ", e + 63 * DAY),
                      ("most_sacred_heart_of_jesus", e + 68 * DAY),
                      ("our_lord_jesus_christ_king_of_the_universe", Y.christ_king)):
        if d == when:
            return (ORDINARY, week) + TEMPORAL[key][:2] + (key,)
    return ORDINARY, week, SUNDAY_6 if sun0(d) == 0 else WEEKDAY_13, GREEN, None


def sanctoral_dates(Y):
    """date -> list of (key, precedence, color) for civil year Y, with transfers applied."""
    out = {}

    def add(d, key, prec, color):
        out.setdefault(d, []).append((key, prec, color))

    for key, (m, day, prec, color, _name) in SANCTORAL.items():
        d = dt.date(Y.y, m, day)
        if key == "joseph_spouse_of_mary":
            if Y.palm <= d <= Y.divine_mercy:
                d = Y.palm - DAY            # Saturday before Palm Sunday
            elif sun0(d) == 0:
                d += DAY
        elif key == "annunciation_of_the_lord":
            if Y.palm <= d <= Y.divine_mercy:
                d = Y.divine_mercy + DAY    # Monday after Divine Mercy Sunday
            elif sun0(d) == 0 and Y.ash <= d:
                d += DAY
        elif key == "immaculate_conception_of_the_blessed_virgin_mary" and sun0(d) == 0:
            d += DAY                        # Sunday of Advent wins; moved to Monday
        elif key == "nativity_of_john_the_baptist" and d == Y.easter + 68 * DAY:
            d -= DAY                        # Sacred Heart wins; anticipated (2022 precedent)
        add(d, key, prec, color)

    add(Y.pentecost + DAY, "mary_mother_of_the_church", MEMORIAL_10, WHITE)
    add(Y.easter + 69 * DAY, "immaculate_heart_of_mary", MEMORIAL_10, WHITE)
    unborn = dt.date(Y.y, 1, 22)
    add(unborn + DAY if sun0(unborn) == 0 else unborn,
        "day_of_prayer_for_the_legal_protection_of_unborn_children", OBSERVANCE_11_5, VIOLET)
    return out


def thanksgiving(y):
    """Fourth Thursday of November."""
    nov1 = dt.date(y, 11, 1)
    return nov1 + ((4 - sun0(nov1)) % 7) * DAY + 21 * DAY


def opt_name(key):
    if key is None:
        return ""
    if key == "thanksgiving_day":
        return "Thanksgiving"
    if key in SANCTORAL:
        return SANCTORAL[key][4]
    return next(v[2] for v in OPTIONAL.values() if v[0] == key)


def psalter_week(d, season, week, Y):
    """Liturgy of the Hours four-week psalter (1-4)."""
    if season == CHRISTMAS:
        # Continues from Advent: Dec 25 keeps Advent 4's week, then +1 each Sunday.
        adv4 = advent1(d.year if d.month == 12 else d.year - 1) + 21 * DAY
        return (3 + (sunday_on_or_before(d) - adv4).days // 7) % 4 + 1
    if season == TRIDUUM:
        return 1
    if season == LENT and week == 0:
        return 4                    # Ash Wednesday to the first Sunday of Lent
    return (week - 1) % 4 + 1


def litday(d, Y=None, sanct=None):
    Y = Y or Year(d.year)
    sanct = sanct if sanct is not None else sanctoral_dates(Y)
    season, week, prec, color, key = temporal(d, Y)
    winner = (prec, key, color)
    commemorated = None
    for skey, sprec, scolor in sanct.get(d, []):
        # Memorials yield to privileged weekdays (late Advent, Christmas octave, Lent);
        # they may still be kept as optional commemorations.
        if sprec >= MEMORIAL_10 and prec <= PRIVILEGED_WEEKDAY_9:
            if prec == PRIVILEGED_WEEKDAY_9 and sprec < OBSERVANCE_11_5:
                commemorated = commemorated or skey
            continue
        # Moveable Marian memorials win over a fixed memorial on the same day
        # (Mary, Mother of the Church: CDW 2018; Immaculate Heart: as romcal).
        moveable_memorial = skey in ("mary_mother_of_the_church", "immaculate_heart_of_mary")
        if sprec < winner[0] or (moveable_memorial and winner[0] >= MEMORIAL_10):
            # The US Day of Prayer keeps the day's color (white or violet Mass is optional).
            winner = (sprec, skey, color if sprec == OBSERVANCE_11_5 else scolor)
        elif sprec <= SOLEMNITY_3:
            raise ValueError(f"{d}: solemnity {skey} impeded by {winner[1]} with no transfer rule")
    prec, key, color = winner

    # Optional memorial for the "optional memorials" setting: only on weekdays that
    # have no higher celebration (or a privileged weekday, as a commemoration).
    opt = None
    if sun0(d) != 0 and prec >= PRIVILEGED_WEEKDAY_9 and key is None:
        opt = commemorated
        if opt is None and d == thanksgiving(d.year):
            opt = "thanksgiving_day"
        if opt is None and (d.month, d.day) in OPTIONAL:
            opt = OPTIONAL[(d.month, d.day)][0]

    lit_year = d.year + 1 if d >= Y.advent1 else d.year
    psalter = psalter_week(d, season, week, Y)
    flags = 0
    is_sunday = sun0(d) == 0
    if not is_sunday:
        if key == "nativity_of_the_lord" or (
                key == "immaculate_conception_of_the_blessed_virgin_mary" and d.day == 8):
            flags |= OBLIGATION         # not when transferred to Monday Dec 9
        elif key in ("mary_mother_of_god", "assumption_of_the_blessed_virgin_mary", "all_saints") \
                and sun0(d) not in (1, 6):
            flags |= OBLIGATION         # US: abrogated when on a Saturday or Monday
    if key in ("ash_wednesday", "friday_of_the_passion_of_the_lord"):
        flags |= FAST | ABSTINENCE
    elif sun0(d) == 5 and season == LENT and prec > SOLEMNITY_3:
        flags |= ABSTINENCE
    return {
        "date": d.isoformat(), "season": season, "week": week, "color": color, "key": key, "opt": opt,
        "flags": flags, "sunday_cycle": "CAB"[lit_year % 3], "weekday_cycle": 1 if lit_year % 2 else 2,
        "psalter": psalter,
    }


NOT_ANTICIPATED = {"christmas_octave", "easter_octave"}


def calendar(first=FIRST_YEAR, last=LAST_YEAR):
    days = []
    for y in range(first, last + 1):
        Y = Year(y)
        sanct = sanctoral_dates(Y)
        d = dt.date(y, 1, 1)
        while d.year == y:
            days.append(litday(d, Y, sanct))
            d += DAY
    # Next celebration after each day (within 63 days), for plain weekdays on the watch.
    nxt = None
    for i in range(len(days) - 1, -1, -1):
        days[i]["next"] = None
        days[i]["next_days"] = 0
        if nxt is not None and nxt - i <= 63:
            days[i]["next"] = days[nxt]["key"]
            days[i]["next_days"] = nxt - i
        if days[i]["key"] and days[i]["key"] not in NOT_ANTICIPATED:
            nxt = i
    return days


def display_name(key):
    if key is None:
        return ""
    return SANCTORAL[key][4] if key in SANCTORAL else TEMPORAL[key][2]


B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"


def generate():
    days = calendar()
    names = [""] + sorted({display_name(d["key"]) for d in days if d["key"]})
    for n in names:
        assert "|" not in n and len(n) <= 24, n
    index = {n: i for i, n in enumerate(names)}
    assert len(names) < 256
    opt_names = [""] + sorted({opt_name(d["opt"]) for d in days if d["opt"]})
    for n in opt_names:
        assert "|" not in n and len(n) <= 24, n
    opt_index = {n: i for i, n in enumerate(opt_names)}
    per_year = {}
    for d in days:
        v = (index[display_name(d["key"])]
             | d["season"] << 8 | d["week"] << 11 | d["color"] << 17 | d["flags"] << 20
             | "ABC".index(d["sunday_cycle"]) << 23 | (d["weekday_cycle"] - 1) << 25)
        o = opt_index[opt_name(d["opt"])]
        w = (index[display_name(d["next"])] if d["next"] else 0) | d["next_days"] << 8 | (d["psalter"] - 1) << 14
        enc = ("".join(B64[(v >> s) & 63] for s in (24, 18, 12, 6, 0)) + B64[o >> 6] + B64[o & 63]
               + "".join(B64[(w >> s) & 63] for s in (12, 6, 0)))
        per_year.setdefault(int(d["date"][:4]), []).append(enc)

    os.makedirs(os.path.join(ROOT, "resources", "liturgy"), exist_ok=True)
    with open(os.path.join(ROOT, "resources", "liturgy", "liturgy.xml"), "w") as f:
        f.write("<!-- Generated by tools/liturgy.py. Do not edit. -->\n<strings>\n")
        f.write(f'    <string id="LitNames">{"|".join(names).replace("&", "&amp;")}</string>\n')
        f.write(f'    <string id="LitOptNames">{"|".join(opt_names).replace("&", "&amp;")}</string>\n')
        for y, codes in per_year.items():
            f.write(f'    <string id="Lit{y}">{"".join(codes)}</string>\n')
        f.write("</strings>\n")
    with open(os.path.join(ROOT, "source", "LiturgyData.mc"), "w") as f:
        f.write("// Generated by tools/liturgy.py. Do not edit.\n")
        f.write("import Toybox.WatchUi;\n\nmodule LiturgyData {\n")
        f.write(f"    const FIRST_YEAR = {FIRST_YEAR};\n    const LAST_YEAR = {LAST_YEAR};\n\n")
        f.write("    // Encoded days for one year (10 chars per day), or null when out of range.\n")
        f.write("    function yearCodes(year) {\n")
        for y in per_year:
            f.write(f"        if (year == {y}) {{ return WatchUi.loadResource(Rez.Strings.Lit{y}); }}\n")
        f.write("        return null;\n    }\n\n")
        f.write("    function names() {\n        return WatchUi.loadResource(Rez.Strings.LitNames);\n    }\n\n")
        f.write("    function optionalNames() {\n        return WatchUi.loadResource(Rez.Strings.LitOptNames);\n    }\n}\n")
    print(f"Wrote {len(days)} days ({FIRST_YEAR}-{LAST_YEAR}), {len(names) - 1} celebration names, "
          f"{len(opt_names) - 1} optional memorial names.")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "generate"
    if cmd == "generate":
        generate()
    elif cmd == "dump":
        with open(sys.argv[2], "w") as f:
            json.dump(calendar(), f, indent=0)
    elif cmd == "show":
        d = dt.date.fromisoformat(sys.argv[2])
        day = litday(d)
        day["name"] = display_name(day["key"])
        day["optional"] = opt_name(day["opt"])
        full = next(x for x in calendar(d.year, d.year + 1) if x["date"] == day["date"])
        day["next"] = display_name(full["next"])
        day["next_days"] = full["next_days"]
        day["season"] = SEASON_NAMES[day["season"]]
        day["color"] = COLOR_NAMES[day["color"]]
        print(json.dumps(day, indent=1))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
