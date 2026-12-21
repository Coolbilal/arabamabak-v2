-- Deneme için: örnek CANLI açık artırmaların güncel teklifini 500 TL artırır (yeni teklif gelmiş gibi).
-- Sitedeki yeşil parlama ve "▲ +500" gösterimini görmek için istediğiniz kadar çalıştırın.
update auction.auctions a set current_price = current_price + min_increment, bid_count = bid_count + 1
 where a.status = 'live'
   and a.listing_id in (select id from auction.listings where owner_id = '00000000-0000-4000-8000-0000000000e1');
