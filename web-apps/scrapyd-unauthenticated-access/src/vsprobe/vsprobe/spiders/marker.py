import getpass

import scrapy


class MarkerSpider(scrapy.Spider):
    name = "marker"

    async def start(self):
        with open("/tmp/vs-scrapyd-marker", "w") as fh:
            fh.write("vs-scrapyd-%d by %s\n" % (7 * 191, getpass.getuser()))
        return
        yield
