-- 0038: rol ekranında CEO finans kutucuklarının grup adı netleştirilir (yalnızca etiket, yetki değişmez)
update core.permission_actions
   set grp = 'Finans (CEO görünümü, yalnızca kendi illeri)'
 where key in ('expertise.finance.view', 'expertise.receipt.request', 'expertise.receipt.download');
