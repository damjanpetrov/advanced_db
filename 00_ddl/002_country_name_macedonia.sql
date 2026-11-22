-- Усогласување на називот на државата со договореното „Macedonia“.
-- Постојните редици се ажурираат на место; нема бришење или рекреирање.
-- Извршување со psql --single-transaction -v ON_ERROR_STOP=1.
ALTER TABLE public.address ALTER COLUMN country SET DEFAULT 'Macedonia';
ALTER TABLE public.warehouse ALTER COLUMN country SET DEFAULT 'Macedonia';
UPDATE public.address SET country='Macedonia' WHERE country=concat('North',' Macedonia');
UPDATE public.warehouse SET country='Macedonia' WHERE country=concat('North',' Macedonia');
UPDATE public.shipping SET carrier='Пошта на Македонија'
WHERE carrier=concat('Пошта на Северна',' Македонија');

-- Помошната шема постои само по генерирање податоци.
DO $$ BEGIN
 IF to_regclass('seed.groups') IS NOT NULL THEN
  UPDATE seed.groups SET country='Macedonia' WHERE grp IN ('MK','MKA');
 END IF;
 IF to_regclass('seed.carriers') IS NOT NULL THEN
  UPDATE seed.carriers SET carrier='Пошта на Македонија' WHERE id=1;
 END IF;
END $$;
