from setuptools import find_packages, setup

setup(
    name="vsprobe",
    version="1.0",
    packages=find_packages(),
    entry_points={"scrapy": ["settings = vsprobe.settings"]},
)
