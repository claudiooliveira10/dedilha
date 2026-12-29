# Dedilha

O iPad como painel de teclas e widgets para o Mac. As alterações feitas num aparelho aparecem no outro.

*Turn your iPad into a panel of keys and widgets for your Mac. Changes made on one device appear on the other.*

![Temas de jogos](docs/temas-jogos.jpg)

## O que faz

- Teclas para abrir apps e sites, correr atalhos, controlar o volume e a música.
- Teclas que abrem apps do próprio iPad, mesmo sem o Mac.
- Widgets: relógio, agenda, notas, meteorologia, temporizadores, o que está a tocar e limites de uso de IA.
- 90 temas desenhados em código e um editor para criar outros.
- Uma extensão do Chrome opcional, para mostrar no painel o que toca no navegador.
- Sem conta, sem anúncios e sem recolha de dados. O iPad e o Mac falam diretamente na rede local, com ligação cifrada.

## Estado

Em desenvolvimento. Ainda não está na App Store.

## Compilar

A app corre a partir do iPadOS 17 e do macOS 14. Para a compilar precisa do Xcode 26 e [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
Scripts/build.sh mac
Scripts/build.sh ipad
```

O primeiro comando assina a app só para o próprio Mac; o segundo compila para o simulador. Para instalar num iPad, crie `Config/Signing.local.xcconfig` com `DEVELOPMENT_TEAM = <a sua equipa>` e abra o projeto no Xcode.

A extensão do Chrome está em `Extensao/` e carrega-se em `chrome://extensions`, com o modo de programador ligado.

## Limites conhecidos

- O iPad só abre apps que tenham um endereço próprio (`youtube://`). O Relógio, a Calculadora e a Câmara, por exemplo, não deixam.
- O uso de IA pergunta ao Claude Code e ao Codex instalados no Mac, com um pequeno script que se guarda uma vez (Definições › Uso de IA). O `claude -p /usage` não está documentado e pode mudar.
- Ainda não foi testada em aparelhos com iPadOS 17 ou macOS 14, nem num Mac Intel.

## Testes

`cd PainelKit && swift test`

O desenho interno está em [ARQUITETURA.md](ARQUITETURA.md).

## Mais temas

![Programação](docs/temas-programacao.jpg)
![Mesa de jogo](docs/temas-mesa-de-jogo.jpg)
![Montra](docs/temas-montra.jpg)
![Setups](docs/temas-setups.jpg)

## Créditos

Meteorologia: [Open-Meteo](https://open-meteo.com). Localidades: [GeoNames](https://www.geonames.org). Ambos com licença [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

Dedilha é independente e não tem ligação à Apple, à Google, à Anthropic nem à OpenAI. Os nomes dos produtos pertencem aos respetivos donos.

## Licença

Todos os direitos reservados. O código está visível para consulta; não é dada autorização para o copiar, alterar ou distribuir.
